# 安全审计报告 — 2026-08-26

## 状态

本次审计覆盖提交 `60fc027` 处的 Live 插件，重点评估计划作为 Discourse 免费托管（free hosting）默认传输层的原生 Mesh WebRTC 架构。LiveKit 被视为可选的自备服务（BYOK）集成，另行单独讨论。

当前建议是：**在以下阻断发布的高危问题解决之前，请勿在免费托管环境启用 Mesh 模式**。

本次审计基于源代码审查及现有自动化测试套件，不能替代针对实际部署环境的 TURN、网络、浏览器及托管配置的实测。

## 威胁模型

本次审计基于以下假设：

- 客户站点管理员受信任去管理其 Discourse 站点，但不得拥有访问底层托管基础设施的权限；
- 普通的已登录用户可能是恶意的；
- 公开房间可能对所有已登录用户开放，或在启用匿名浏览时对所有人开放；
- 恶意参与者完全控制自己的浏览器，不受 Live 客户端 UI 限制；
- 房间在线状态与参与者角色必须是服务端权威的安全边界，而非仅作参考的客户端状态；
- 由于插件将在共享免费托管平台上运行，抗拒绝服务（DoS）能力至关重要。

## 摘要

| 严重级别 | 发现项 | 托管状态 |
| --- | --- | --- |
| 高危 | 具备房间访问资格的用户可建立隐形 Mesh 连接并窃听其他参与者的麦克风 | 发布阻断项 |
| 高危 | 信令、加入、在线状态及房间容量控制允许低成本放大攻击与资源耗尽 | 发布阻断项 |
| 中危 | 舞台房间听众可在无发言权限的情况下向发言人发布音频 | 已修复 — 见发现项 3 |
| 中危 | `logged_in_users` 权限的 MessageBus 广播可能将房间广播暴露给匿名订阅者 | 需修复或禁止受影响的配置 |
| 运维要求 | Mesh 会暴露对端 IP 地址，且缺少安全的仅 TURN 临时隐私模式 | 托管/隐私前置要求 |
| 高危 | 可选 LiveKit URL 为客户管理员制造了服务端请求伪造（SSRF）边界 | 已修复 — 见发现项 5 |

## 发布阻断级发现项

### 1. 隐形 Mesh 麦克风窃听者

**严重级别：** 高危

**状态：** 已在本次审计后修复 —— 信令、心跳与状态接口现已绑定至由 `join` 签发、由 `livekit_token` 轮换、并在离开/踢出/TTL 过期时吊销的服务端认证参与者会话（participant session）；转发器会丢弃没有活跃会话的接收者，并携带序列化后的发送者信息以便早到的 offer 也能渲染出可见参与者。参见 `spec/requests/live/rooms_controller_spec.rb`（`"#signal participant session enforcement"`）中的回归测试。

**受影响代码：**

- `app/controllers/live/rooms_controller.rb`、`RoomsController#signal`
- `app/services/live/signal_relay.rb`
- `assets/javascripts/discourse/lib/live/mesh-signal-handler.js`
- `assets/javascripts/discourse/lib/live/peer-manager.js`
- `assets/javascripts/discourse/lib/live/presence-pending-peers.js`
- `assets/javascripts/discourse/app/services/live-webrtc.js`

`RoomsController#signal` 仅校验发送者是否有权加入房间，但既不要求发送者也不要求接收者当前实际在房间中在线。它会将经认证的发送者 ID 转发给任意正整数接收者用户 ID。

对于非舞台房间，当发送者不在 `active_participants` 列表中时，`MeshSignalHandler` 会刻意接收其 offer 或 ICE candidate。这是为了应对信令比花名册更新早到达的合法竞态，但同时它也将来自未在场用户的 offer 当成了对方已在同一房间内的凭证——而服务端从未建立过该凭证。

当受害者接受该 offer 时，`PeerManager#create` 会立即将受害者的本地麦克风轨添加到新建的对等连接中。活跃参与者的麦克风默认处于开启状态。该不在场对端会被保留 15 秒宽限期，在此期间媒体流可以正常传输；而反复发送 offer 可以不断续出新的连接窗口。

因此，一名有权加入开放房间的已认证用户能够：

1. 从房间花名册中识别出一位活跃参与者；
2. 在不加入房间的情况下直接向该参与者发送 SDP offer；
3. 收到该参与者的 SDP answer 与 ICE candidates；以及
4. 在完全不出现在可见参与者花名册中的前提下，收听该参与者已开启的麦克风。

该漏洞无法绕过私密房间成员限制：攻击者仍需本来就有权加入该房间。但它绕过了用户的基本安全预期——即所有接收房间媒体的人都应当在参与者列表中可见。

现有测试覆盖固化了这一不安全行为：

- `spec/requests/live/rooms_controller_spec.rb` 向未加入房间的接收者发送信令；
- `test/javascripts/unit/services/live-webrtc-test.js` 包含 `"honors an early offer from a participant whose presence has not propagated yet"` 用例，并断言未在场发送者能够收到 answer。

#### 设计约束

信令故意与客户端花名册在线状态解耦：过去将 WebRTC 建连卡在接收者本地 `active_participants` 快照上，曾导致长达数月的间歇性连接失败，因为 MessageBus 花名册传播会与首批信令产生竞态。必须保留这一解耦设计。因此修复方案应当是由 `join` 同步建立**服务端签发认证的参与者会话**，而不是要求花名册在线状态先传播到位才允许接收信令。

#### 必需修复措施

- 让 `join` 生成随机的 `participant_session_id`，与在线状态一同存入 Redis 并返回给客户端。该操作由服务端权威同步完成，绝不会与 MessageBus 花名册投递产生竞态。
- 要求 `signal`、`heartbeat` 和 `state` 必须携带有效且未过期的参与者会话；服务端在转发前校验该会话确实属于当前已认证用户及当前房间实例。
- 在转发信令时附带服务端认证的会话标记，使接收端即使在本地花名册快照尚未同步时也能安全接收早到的 offer。切勿仅凭收到客户端构造的 SDP offer 就推断其房间成员身份，也不要以本地花名册作为接收门禁。
- 在离开、被踢出或在线状态 TTL 过期时吊销会话的信令权限，并及时拆除对应对等连接。
- 收到早到 offer 时展示由服务端序列化提供的“连接中”参与者，杜绝隐形媒体连接，确保所有接收房间媒体流的人均可见。
- 回归测试必须同时覆盖安全边界与可靠性修复：
  - 花名册广播延迟 + 有效参与者会话 → offer 被接受；
  - 有房间资格但无参与者会话的用户 → 信令被拒绝；
  - 离开并重新加入后使用旧会话 → 信令被拒绝；
  - 被踢或 TTL 过期 → 该会话无法再发送信令；
  - offer 排队期间接收者离开 → offer 被丢弃。

### 2. 控制面放大攻击与房间容量绕过

**严重级别：** 在共享/免费托管下为高危

**状态：** 已在本次审计后修复。已落地的限制及其设计依据如下：

- 信令 Schema：仅允许 `offer`、`answer` 和 `candidate` 三类事件，每种类型具有严格数据结构，由 `Live::SignalValidator` 校验 —— SDP 最大 32 KiB，candidate 体积最大 2 KiB 且仅限四个标准 ICE 字段，每次请求每个接收者最多 25 个事件，接收者人数受限于房间有效容量减一，单次请求信令总负载上限 1 MiB，并移除未使用的任意 `metadata` 字段。任何一项违规都会在发布任何消息前整批拒绝。转发器现在对每个接收者仅发布一条包含有序事件批次的 MessageBus 信封（此前为每个事件发布一条）；接收端按顺序解包批处理，同时仍兼容旧版单条事件。
- 信令速率限制按实际转发的事件数计费，而非仅按 HTTP 请求数计费，从而既能放行整房间的 Trickle ICE 突发，又能在占用 MessageBus 资源前拦截持续滥用：每 10 秒最多 30 次请求、每用户每分钟最多 5,000 个事件（约为 50 人同时建连伴随一次 ICE 重启突发量的 4 倍）、每房间每分钟最多 100,000 个事件（50 人同时突发），通过加权限流器 `Live::ControlPlaneLimiter` 实施。客户端 75 ms 的 candidate 批处理与 200 ms 的 HTTP 批处理保持不变；仅增加了单接收者达到 20 个事件时提前刷新发送，以稳稳低于单接收者上限。
- 容量控制：在线状态通过 Lua 脚本（`ParticipantTracker.add_within_capacity`）原子化准入，先清理过期在线状态、放行已有参与者刷新（即使房间已满），并在达到有效容量上限（`room.max_participants` 与新增站点上限 `live_max_room_participants` 默认 50 中的较小值）时拒绝新加入者。并发加入无法突破上限；满员返回 422。
- 加入限流（每用户每分钟 30 次）与幂等性：携带当前活跃参与者会话的重复 join 仅刷新授权，而不会轮换会话、新建第二条统计分析会话、重复触发徽章/邀请钩子或重播花名册。携带已被取代旧会话的 leave 请求会被忽略，因此陈旧标签页绝不会吊销新标签页的会话。持有有效会话的 heartbeat 仍可恢复短暂掉线的在线状态；join 依然是初始授予参与者权限的唯一操作。
- 其他控制面接口：状态变更必须包含受支持字段，无实际变化时短路返回（不写入、不广播花名册），且限流为每 10 秒 40 次；无效参与者会话尝试限流为每分钟 30 次；举手操作要求参与者会话，而版主驳回保持不受影响。
- 直接呼叫：在创建临时房间前先校验每日邀请配额，响铃失败会销毁房间而非使其成为孤儿，通过分布式互斥锁将每位创建者的活跃临时房间限制为最多 10 个，共同在线统计任务在站点容量上限保护下惰性遍历用户对，而不再一次性物化全量组合。

回归测试：`spec/requests/live/rooms_controller_spec.rb`（`"#signal validation"`、`"#signal rate limits"` 以及 join 容量/幂等性与旧会话离开测试）、`spec/services/live/participant_tracker_spec.rb`（`".add_within_capacity"` 含并发测试）、`spec/requests/live/calls_controller_spec.rb` 以及 `spec/services/live/ephemeral_room_manager_spec.rb`。

**受影响代码：**

- `app/controllers/live/rooms_controller.rb`
- `app/services/live/participant_tracker.rb`
- `app/models/live/room.rb`
- `app/services/live/signal_relay.rb`
- `app/jobs/scheduled/live/update_co_presence.rb`
- `app/controllers/live/calls_controller.rb`
- `app/services/live/ephemeral_room_manager.rb`
- `app/services/live/room_inviter.rb`

多个单次开销较低的操作可被放大为数据库、Redis、MessageBus、浏览器与 WebRTC 的沉重负载：

- `signal` 没有速率限制。它接受任意批量消息与事件，并对每个事件发一次 MessageBus 发布。信令类型、接收者数量、事件数量、SDP 体积与 candidate 体积均缺乏本地边界限制。
- `join` 不具备幂等性。启用统计分析时，即使该用户已经处于在线状态，每次请求仍会新建一条 `Live::Session` 记录。在线状态元数据中仅保留最新一条会话 ID。
- `heartbeat` 可以为从未调用过 `join` 的用户凭空创建在线状态。
- `state` 可以为有权加入但并未在场的用户写入元数据并广播完整的参与者花名册。
- `Room#max_participants` 虽校验配置值，但 `join` 从未强制执行它。这对连接数呈平方级增长的全互联 Mesh 房间尤为危险。
- 定时共同在线计算任务会物化出所有活跃用户的两两配对，同样制造平方级计算量；
- 直接呼叫在每日邀请限流器检查之前就创建了临时房间。一旦邀请次数耗尽，重复尝试会遗留大量临时房间直至定时清理。

#### 必需修复措施

- 在写入在线状态时原子化强制执行 `max_participants`。检查与写入绝不能是两个存在竞态的独立 Redis 操作。
- 使 `join` 对当前房间实例保持幂等，每位用户在单个房间实例中最多保留一条打开的统计分析会话。
- 使 `join` 成为建立在线状态的唯一入口。要求 heartbeat、状态变更、信令、举手及类似参与者操作必须持有有效参与者会话（见发现项 1）。
- 为 join、state、heartbeat 失败及 signaling 添加按用户和按房间的速率限制。
- 对 `offer`、`answer` 和 `candidate` 信令类型做白名单校验并验证其预期结构。
- 对每次请求的接收者数、单接收者事件数、SDP 字节数、candidate 字节数、请求总字节数以及排队中的待发送 candidate 数设置明确上限。
- 在创建临时房间之前先执行直接呼叫与邀请限流，并限制每位用户同时拥有的活跃临时房间数。
- 增加面向负载的房间容量及超大/批量信令拒绝测试。

## 重要 Mesh 发现项

### 3. 舞台发布权限仅由客户端强制执行

**严重级别：** 中危

**受影响代码：**

- `assets/javascripts/discourse/lib/live/roster-handler.js`
- `assets/javascripts/discourse/lib/live/mesh-signal-handler.js`
- `assets/javascripts/discourse/lib/live/peer-manager.js`
- `assets/javascripts/discourse/lib/live/remote-stream-registry.js`

舞台听众需要与发言人建立对等连接才能收听舞台声音。因此当任意一方允许发言时，Mesh 拓扑都会保留这条连接。被修改过的听众客户端即使会被服务端拒绝取消静音的状态请求，仍可以直接向该连接挂载麦克风轨道。

接收端的发言人会直接注册并播放传入的麦克风轨道，而未核查远端参与者究竟是版主还是发言人。因此恶意听众可以向发言人和版主传输音频。虽然该音频不会自动转发给其他听众，但这依然绕过了舞台管控并能实施定向骚扰。

同样的信任边界也适用于其他 Mesh 媒体限制：诸如静音、开启视频和屏幕共享等客户端上报状态，并不能证明恶意浏览器实际往对等连接里塞了什么轨道。

#### 必需修复措施

- 收到媒体轨道时，在注册或播放之前先核查权威的房间角色与房间媒体策略。
- 丢弃远端角色无权发布的麦克风、摄像头、屏幕与屏幕音频轨道。
- 将诚实听众的 transceiver 配置为仅接收（`recvonly`），但仅将其视为纵深防御而非安全边界。
- 角色或房间策略变更后立即重新评估所有活跃轨道。
- 增加浏览器测试，直接模拟由听众创建的音轨，而非仅测试 UI 状态切换。

**状态：** 已在本次审计后修复（Mesh 接收端媒体策略）。

- `remoteTrackAllowed`（`lib/live/stage-roles.js`）作为接收端安全边界：在注册或播放任何远端轨道之前，核查服务端广播花名册中的发送者角色以及房间的媒体策略。在舞台房间中，仅版主和发言人可以传递任何媒体；视频和屏幕音频轨道还需额外满足房间的 `video_allowed`。不允许的轨道会被立即停止（stop），绝不会进入流注册表、音频监视器、转录管线或播放器。
- 两条 Mesh 注册路径均经过该守卫（`LiveWebrtcService#registerRemoteTrack`）：`PeerManager` 的 `ontrack` 以及花名册处理器的视频重新注册。LiveKit 路径保持不变：在 LiveKit 上，SFU 会在服务端强制校验每用户的发布授权（令牌中的 `canPublish`/`canPublishSources` 及 `UpdateParticipant`）。
- 角色变更时重新评估：`role_change` 消息原本就会拆除对等连接及其媒体流；此外，现在每次花名册广播都会扫描舞台 Mesh 房间中已注册的流，并立即丢弃新角色无权发布的参与者的媒体（覆盖了仅通过花名册刷新下达的降级场景）。
- 纵深防御：诚实的舞台听众现在会以 `recvonly` 创建预协商的视频和屏幕音频 transceiver，并以 `recvonly` 应答发言人的 offer（听众因无本地流，其麦克风 m-line 原本就已是仅接收）。晋升会重建所有对等连接，因此活跃连接上不会中途改变方向。这并非安全边界——接收端校验才是。
- 测试（`test/javascripts/unit/services/live-webrtc-test.js`）：听众发来的麦克风轨道到达发言人时会被停止且绝不注册；发言人的麦克风仍可正常向听众播放且听众 transceiver 保持仅接收；在禁止视频的房间中视频轨道会被丢弃，一旦允许后再注册；花名册刷新降级参与者会立即丢弃其已注册的媒体。现有的多会话系统测试（舞台发言队列、实时房间、视频、字幕）无需修改全数通过，证实合法的舞台晋升与媒体流在新边界下均正常工作。

### 4. 仅限登录用户的 MessageBus 广播可能到达匿名订阅者

**严重级别：** 中危

**受影响代码：**

- `lib/live.rb`、`Live.public_room_message_bus_targets`
- `app/services/live/room_broadcaster.rb`
- `app/services/live/directory_broadcaster.rb`

`everyone`、`anonymous_users` 和 `logged_in_users` 这几个自动用户组没有可枚举的 `group_users` 数据库行。Live 对这三者均采取不指定 MessageBus 目标的方式进行广播。

当站点本意就是对所有人开放访问时，这样做没有问题；但在允许匿名浏览的站点上，这并不等价于 `logged_in_users`。HTTP 房间目录接口会拒绝匿名访问，但可预测且未定向的房间及目录 MessageBus 频道仍然会把房间元数据、参与者身份和参与者状态投递给匿名订阅者。

#### 必需修复措施

- 不要把 `logged_in_users` 等同于无限制受众。
- 增加经认证的投递机制，或从无定向频道中移除敏感负载。
- 在修复之前，在启用了匿名浏览的站点上拒绝或锁定禁止使用 `logged_in_users` 配置。
- 在现有 HTTP 鉴权测试之外补充匿名 MessageBus 订阅测试。

## Mesh 隐私与 TURN 要求

**分类：** 运维/隐私要求

Mesh WebRTC 媒体在浏览器之间是端到端加密的，但直连 ICE 连通性测试会向对端暴露网络 IP 信息。所配置的 STUN 服务也会观测到客户端的公网 IP 与请求时间。默认配置使用 Google 和 Twilio 的公共 STUN 端点。

Live 提供了 Mesh 隐私警告并默认启用。用于托管服务时，除非经过明确的托管策略决策，否则不应允许客户管理员关闭该警告。

静态 TURN 凭据会下发给每位参与者，且可被复用于普通中继流量。基于密钥派生的动态 TURN 凭据更好，但当前 12 小时的有效期对于公共免费托管服务来说过长。目前的传输策略在使用动态派生 TURN 时依然保留直连尝试，因此尚未提供基于临时凭据的纯中继（relay-only）模式。

#### 托管要求

- 明确文档说明对端 IP 暴露及默认第三方 STUN 行为。
- 在托管站点上保持 Mesh 隐私警告处于开启状态。
- 为 TURN 服务配置带宽、分配数与防滥用配额。
- 使用可归属到具体租户和用户的短期 TURN 凭据；切勿在托管服务中使用全局共享静态凭据。
- 为要求隐藏对端 IP 的客户新增支持纯中继（relay-only）策略，并配合基于密钥派生的临时凭据使用。
- 独立于 Discourse 请求限流之外单独监控 TURN 使用量。

## 可选自备（BYOK）LiveKit 发现项

LiveKit 不属于初期托管服务产品的一部分。如果客户管理员无法访问这些设置及相关的出站调用，以下发现项不构成 Mesh 上线的阻断项。

### 5. 客户可控的 LiveKit URL 允许发起服务端请求

**严重级别：** 当在共享托管环境暴露时为高危

**受影响代码：**

- `config/settings.yml`
- `app/validators/live_livekit_policy_validator.rb`
- `lib/live/livekit/twirp.rb`
- `lib/live/livekit/health_check.rb`
- `app/jobs/regular/live_livekit_probe.rb`
- `plugin.rb` 设置变更回调

校验器仅要求以 `ws://` 或 `wss://` 开头。`Twirp.post` 将该值转换为 HTTP(S) 并向固定的 LiveKit Twirp 路径发起服务端 POST 请求，而未拒绝回环地址、内网私有地址、链路本地地址、云元数据地址或其他托管内部地址。连通性报错还会将 HTTP 状态码和截断后的响应体暴露给管理员。

因此，客户管理员可能利用自备配置（BYOK）和连通性探测来访问原本不向托管网络外部暴露的内部服务。

#### 必需修复措施

- 在修复之前，锁定或从客户管理后台隐藏 LiveKit 设置。
- 在生产环境中强制要求 `wss://`。
- 解析并校验每一个目标地址，拒绝 IPv4 和 IPv6 的回环、私网、链路本地、组播、未指定及托管保留网段。
- 在实际建立连接时重新校验以防范 DNS 重绑定（DNS rebinding），并以出站网络策略作为第二道边界。
- 优先使用平台方控制的出口代理或显式主机名白名单。
- 切勿向客户管理员返回上游响应体。

**状态：** 已在本次审计后修复（通过 `FinalDestination` 进行目标地址审查）。

- `Live::Livekit::Twirp.post` 现在改用核心的 `FinalDestination::HTTP`（替代 Excon）发起所有 LiveKit HTTP 调用。它会自行解析主机名，将每一个解析出的地址与私有/回环/链路本地/保留 IPv4+IPv6 网段及 `blocked_ip_blocks` 比对过滤，仅将审查通过的地址交给 Socket 层——并且每次连接均重新解析，一并解决了 DNS 重绑定问题。`allowed_internal_hosts` 作为平台运维可控的逃生通道保留给有意部署在内网的场景。
- 被拦截的目标地址向管理员展示固定文案（“解析到了本服务器不允许访问的地址”）；同步调用安全失败（返回 false），不会向触发请求抛出异常。
- 为 `live_livekit_url` 新增 `LiveLivekitUrlValidator`：必须是仅包含主机名且无内嵌凭据的纯 `ws(s)://` 源地址，且生产环境强制使用 `wss://`。`LiveLivekitPolicyValidator` 现在要求 URL 必须通过同一校验后才能启用任何非 `disabled` 策略，防止历史遗留的无效 URL 被激活。
- 上游响应体不再传回客户管理员：探测与 Egress 错误仅携带 HTTP 状态码；截断后的响应体仅写入服务端日志供运维排查。
- 测试：`spec/lib/live/livekit/room_service_client_spec.rb`（通过 `FinalDestination::TestHelper.stub_to_fail` 验证探测与同步调用均拒绝不允许的地址；探测错误不包含上游响应体）、`spec/lib/live/livekit/egress_client_spec.rb`（错误结果不包含上游响应体），以及 `spec/validators/live_livekit_url_validator_spec.rb`（格式校验、拒绝凭据、生产环境强制 wss）。
- 该发现项的托管指导中仍待落实的部分：作为第二道防线的平台出口代理/主机名白名单，以及在发现项 6 解决前继续在共享托管上对客户管理员隐藏这些设置。

### 6. LiveKit 在线状态与媒体会话生命周期脱节

**严重级别：** 启用 LiveKit 时为中到高危

`RoomsController#leave` 会移除 Discourse 在线状态，但除非整个房间变空，否则不会移除该参与者在 LiveKit 上的媒体会话。被修改过的客户端可以在从 Discourse 花名册消失后继续连接在 SFU 上。

踢人操作会调用 `RemoveParticipant`，但被踢用户依然有资格对公开房间请求新令牌。对于自建 LiveKit，移除操作也不会吊销已缓存的令牌。LiveKit 官方文档明确指出，自建部署必须使用较短的令牌有效期，并在移除参与者后避免签发替代令牌：

<https://docs.livekit.io/frontends/reference/tokens-grants/#token-revocation>

在开放 BYOK 之前，显式离开应当驱逐 SFU 参与者，踢人应当写入针对当前房间实例的拒绝条目，且令牌签发应遵守该条目。

## 较低优先级观察项

### 联系人接口鉴权

`ContactsController#index` 要求已登录用户且开启统计分析，但未调用 `guardian.can_access_live?`。被移出允许用户组的用户依然可以继续拉取自己历史上的常联系好友、通话时长和会话次数。

### 客户端可控的邀请归因

`RoomsController#join` 接受 `invited_by` 参数，而 `Live::Invite.redeem!` 会直接创建一条已兑换的链接邀请记录，却未证明确实存在带签名的链接或待处理的邀请。用户可以将自己的加入归因给他人，从而操纵邀请统计或触发徽章钩子。

建议改用带签名的邀请令牌，或仅允许兑换服务端事先创建的待处理邀请。

### 统计数据保留期

统计分析默认启用，保留期为 400 天。定时清理任务会删除会话与共同在线记录，但邀请历史没有对应的保留期清理任务。删除用户时会有意保留关联了已删除用户引用的历史行。

在上线托管服务前，需明确文档说明会话、共同在线、邀请归因及任何录制元数据的收集、导出、删除、假名化及保留策略。

## 正向安全特性

本次审计也确认了多项扎实的安全基础：

- Guardian 校验一贯严格保护房间可见性、私密成员资格、房间管理、邀请以及绝大多数参与者操作；
- 需要认证的状态变更接口保留了标准的 Discourse CSRF 防护；
- 房间描述使用 `PrettyText` 渲染，模板采用安全转义输出；
- 聊天内容与频道可用性委托给 Chat 自身的 Guardian 校验；
- LiveKit 参与者令牌采用限定房间和身份的最小授权、短期过期、按角色控制发布权限，且不赋予数据/管理权限；
- LiveKit Webhook 在处理前会校验签名令牌及请求体哈希；
- 保密的 TURN 与 LiveKit 设置未暴露为客户端站点设置；
- Mesh 媒体直接在 WebRTC 对等端之间传输，而不经过 Discourse 应用服务器；
- 浏览器语音转文本默认在本地运行，不会将通话音频上传到转录服务。

本次审计未发现明显的 SQL 注入、任意文件执行、未鉴权的房间管理或直接模板 XSS 路径。

## 已执行的验证

针对提交 `60fc027` 运行了以下检查：

- 聚焦安全相关的 Ruby 测试套件：188 个用例，0 失败；
- Live JavaScript 测试套件：181 个测试，0 失败；
- 生产依赖审计：无已知安全公告；
- 全量依赖审计：11 个高危、4 个中危、1 个低危公告，全部来自 lint/构建依赖链，而非所审计的线上运行时构建产物；
- 审查了数据库迁移脚本中的外键、数据保留与清理行为；
- 添加本报告前，插件工作树保持干净。

通过现有测试仅能确认当前已实现的行为，并不能缓解上述发现项。特别是当前的信令测试明确允许未在场的发送者与接收者。

## 建议修复顺序

1. ~~将信令绑定到服务端签发认证的参与者会话（由 `join` 创建，离开/踢出/TTL 时吊销）并补充隐形窃听者回归测试，同时保持 WebRTC 建连与花名册传播解耦。~~ 已完成 —— 见发现项 1 状态。
2. ~~原子化强制执行房间容量限制；使 join 幂等；为控制面添加速率、结构与体积限制。~~ 已完成 —— 见发现项 2 状态。
3. ~~在接收端浏览器强制执行舞台发布策略。~~ 已完成 —— 见发现项 3 状态。
4. 修正仅限登录用户的 MessageBus 投递。
5. 制定托管环境 TURN、隐私、数据保留与监控策略。
6. 在 SSRF 与媒体会话生命周期问题解决前锁定 LiveKit BYOK 设置。SSRF 已完成 —— 见发现项 5 状态；媒体会话生命周期脱节（发现项 6）仍待解决。
