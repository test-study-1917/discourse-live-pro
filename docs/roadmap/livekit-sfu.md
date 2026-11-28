# 可选 LiveKit SFU 支持

关于允许管理员授权外部机器人账号加入的扩展设计，请参阅[外部 Agent 参与](./agent-participation.md)。该扩展保留本文档所述的真人在线状态路径，仅针对已授权的 Agent 会话补充由托管服务方维护的在线状态。

本文档细化了 [video-screenshare.md](./video-screenshare.md) 中暂未纳入的“SFU 集成（后续独立工作）”部分。本文档按可由编码代理逐 PR 执行的方式编写（见第 9 节）。文中的行号引用均基于插件提交 `123a826`（2026-07-08）——修改代码前请重新核对，并将方法名视为稳定锚点。

**目标**：需要支撑大量同时视频通话的企业客户可以自行部署 [LiveKit](https://livekit.io) 服务器，并将插件指向该服务器。其余所有站点则保持现有的纯 P2P Mesh 模式，逐字节完全不变。

**非目标**：通话中途在 Mesh 与 SFU 之间热迁移、LiveKit Cloud 计费集成、录制/Egress（本文中的令牌/房间命名打通仅是其前置条件，不涉及更多内容）、取代 Mesh 作为默认模式。

---

## 1. 设计概要

LiveKit 作为 `live-webrtc.js` 内部一个按房间生效的传输分支**并列**加入 Mesh 旁侧，而不是抽象为正式的传输层接口重构。现有 Mesh 路径（glare 冲突处理、offer 重试、ICE 重启检测、`peer-manager.js` / `signaling.js` 中的 transceiver 预分配以及加入竞态缓冲）已经过实战检验，**不进行抽取、重写或适配器包装**。该服务本身已有清晰的天然接缝，体现在以下三处：

- **出站（Outbound）**：媒体流仅在三处触达传输层——对等连接创建（`peer-manager.js:209–250`）、`#replaceTrackOnAllPeers`（service 约 `:2630` 行）以及 `#syncVideoSenders`（约 `:1414` 行）。
- **入站（Inbound）**：所有远端媒体均通过 `#registerRemoteTrack(roomId, userId, track, streams)`（约 `:2395` 行）进入，并通过 `#removeRemoteStream`（约 `:2454` 行）移除。下游所有逻辑（按用户的 MediaStream 注册表、`attachStream`、音量/拒听、`AudioMonitor` 说话检测）均直接操作普通 `MediaStream`。
- **控制面**：UI 组件只消费服务的公开 API；没有任何组件直接接触 `RTCPeerConnection`。

因此：

1. 每个活跃房间实例都会被打上传输模式标签（`"mesh"` | `"livekit"`），**由服务端在 join 响应中决定**并在 Redis 中锁定该房间实例的整个生命周期。
2. Mesh 专属调用点增加 `if (this.#isMeshRoom(roomId))` 守卫——纯增量守卫，对默认 Mesh 安装而言恒为真。
3. 新增一个类 `LivekitRoomSession`，将 `livekit-client` 接入 `PeerManager` 原本使用的**同一组**回调（`#registerRemoteTrack`、`#removeRemoteStream`），从而让远端媒体注册表和所有 UI 组件完全保持零改动。

在线状态、会话、徽章、共同在线、用户状态、管理统计、提示音效、空闲/AFK 检测以及花名册 UI 全部继续走现有的 REST join/heartbeat/leave/state + Redis + MessageBus 技术栈，全程不触碰媒体层——从构造上就保证了**两种传输模式下行为完全一致**。

## 2. 关键决策

| 决策点 | 选择方案 | 原因 |
|---|---|---|
| 在线状态/会话 | 两种传输模式均保留 REST 心跳 + Redis + MessageBus；LiveKit Webhook 仅作为可选的对账兜底机制（PR 8） | 会话、徽章、共同在线、用户状态、管理统计以及匿名目录查看全部依赖 `ParticipantTracker` + `Live::Session`。若将 Webhook 作为权威来源，会导致所有下游消费方逻辑分叉并破坏匿名目录浏览。心跳机制可保证两种传输模式产生完全一致的统计分析数据且零改动。 |
| LiveKit JS 分发方式 | 将打包后的 ESM bundle 放到 `public/javascripts/livekit/` 下，在加入房间时动态 `import()` | 与 mediapipe 先例保持一致（`background-blur.js:39–51` 按 URL 动态导入内置资源）。P2P 路径零 LiveKit 字节下发与解析；与 Discourse 核心构建流程解耦。锁定版本并提交入库，通过类似 `scripts/build-dtln-worklet.sh` 的脚本重建。 |
| Ruby 依赖 | 不引入新 gem。使用核心自带的 `jwt` gem 签发 JWT；手写三个 Twirp-JSON RoomService 调用（约 60 行） | 令牌是稳定且文档完备的 HS256 JWT；RoomService 只需向 `/twirp/livekit.RoomService/*` 发送带 `roomAdmin` JWT Bearer 头的普通 JSON POST。避免插件引入 gem 带来的版本锁定与启动摩擦。 |
| 传输策略 | 加入时由服务端决定；按活跃房间实例锁定；策略枚举为 `disabled \| per_room \| all_rooms`。不做基于人数阈值的自动升级 | 通话中途从 Mesh 迁移到 SFU 需要双连接无缝切换——风险极高，违背零回归原则。静态按房间实例解析即可满足企业诉求（“我们的全员大会房间走 SFU”）。若日后有按人数阈值的需求，也只需在解析器中增加 5 行静态逻辑。 |
| 静音 / PTT 语义 | 在 LiveKit 上同样保持翻转 `track.enabled`（静音帧经 SFU 传输，由 DTX 抑制带宽）；不使用 LiveKit 的 `setMuted` | 两条传输路径代码完全一致（`toggleMute` 约 `:652`，PTT 约 `:2767`）；PTT 延迟零差异。花名册静音状态原本就通过 `POST /state` 作为在线状态元数据传播，而非依赖媒体状态。 |
| SDK 选项 | `adaptiveStream: false`、`dynacast: true`、开启音频自动订阅 | `adaptiveStream` 依据挂载 DOM 元素的可见性来调整画质/暂停流——这与由服务持有的媒体元素不兼容（会导致“不可见”的视频被误暂停）。关闭音频 `autoSubscribe` 一旦出现订阅 bug 就会导致无声——这是实时语音产品最致命的故障模式。 |
| 客户端密钥安全 | 新增设置项均不设为 `client: true` | URL 与令牌仅通过实际解析为 LiveKit 的房间的 join 响应下发给浏览器。（有意避免重复 `settings.yml:30–33` 中向所有客户端下发 TURN 凭据的模式。） |

## 3. 传输层接缝契约

以下列出 `live-webrtc.js` 中按传输模式分支的精确调用点。`LivekitRoomSession` 必须满足右栏的契约要求。

### 服务 → 传输层（出站）

| 调用点（当前 Mesh 实现） | LiveKit 分支 |
|---|---|
| `#handleParticipants`（约 `:1960–2012`）中的对端创建/销毁对比 → `#createAndOfferPeer` | 无操作——SFU 无需按对端建连。用守卫包住该代码块。**但是**在 LiveKit 房间中仍须执行花名册对比，以清除已不在花名册中的身份所对应的注册表条目（见第 5 节幽灵参与者规则）。 |
| `#replaceTrackOnAllPeers(newTrack)`（约 `:2630`）——降噪开关 / 麦克风切换 / 门限穿越 | `session.replaceAudioTrack(newTrack)` → `LocalAudioTrack.replaceTrack()` |
| `#syncVideoSenders`（约 `:1414`）——按观看者 `replaceTrack` | `session.syncLocalVideo(videoTrack, screenAudioTrack, kind)` → 发布/取消发布；接收门控转移到订阅端 |
| `#applyVideoQuality` / `#applyScreenAudioQuality`（约 `:1462`、`1528`）——Mesh 按观看者数量的码率阶梯 | 替换为发布选项 + 订阅端分层选择（见第 5 节画质规则） |
| `setWatching(roomId, watching)`（约 `:1141`）——POST `/state` + 发送端门控 | 保留 POST 请求（花名册标记在两种模式下共同驱动宫格渲染）**并额外调用** `session.setVideoSubscriptionsEnabled(watching)` |
| 角色变更时的 `#reconnectAllPeers()`（约 `:2248`） | `session.refreshPublications()` —— 按新的发言权限发布或释放麦克风 |
| `leave()` → `#teardownRoom`（约 `:1704`） | `session.disconnect()`，并从 session map 中移除。现有的 peerManager/signaling 清理调用对 LiveKit 房间自然为空操作（空 map）——无需额外守卫。 |
| `iceServers` / `iceTransportPolicy` getter（约 `:226–267`） | 不使用——LiveKit 自带 ICE/TURN。Getter 保持仅 Mesh 使用，无需加守卫。 |

### 传输层 → 服务（入站）—— 与 PeerManager 相同的回调

| LiveKit 事件 | 服务回调 |
|---|---|
| `RoomEvent.TrackSubscribed(track, pub, participant)` | `#registerRemoteTrack(roomId, userId, track.mediaStreamTrack, streamsArg)`；当 `pub.source === ScreenShareAudio` 时传 `streamsArg = []` —— 在零改动 `#registerRemoteTrack` 的前提下保留“裸音轨 = 屏幕音频”约定（约 `:2414`）—— 其余情况传 `[participantStream]` |
| `RoomEvent.TrackPublished` | 将当前的观看状态应用到新发布的轨道上：在 `setWatching(false)` 期间创建的摄像头/屏幕/屏幕音频发布必须初始保持**未订阅**；麦克风发布则始终订阅 |
| `RoomEvent.TrackUnsubscribed` / `ParticipantDisconnected` | `#removeRemoteStream(roomId, userId)`（约 `:2454`） |
| `RoomEvent.Disconnected(reason)` | `DUPLICATE_IDENTITY` → **仅本地清理**（第 5 节）；其他终止原因 → 重连阶梯（第 7d 节），随后 `leave(room)` + Toast 提示 |
| `Reconnecting` / `Reconnected` | 记录日志 + 递增 `connectionRevision` |
| `connect()` 拒绝/失败 | 客户端无法连接 SFU 失败路径（第 7f 节） |

`userId` 映射：LiveKit `participant.identity` = `String(user.id)`。会话层在调用回调前会将其解析回数字，使注册表键与花名册参与者 ID 匹配——`remoteStreamFor(roomId, userId)`（`video-tile.gjs`）无需任何改动即可工作。

### 明确保持不变的部分

`lib/live/peer-manager.js`、`lib/live/signaling.js`、`room-message-queue.js`、所有媒体处理管线库（`noise-suppression.js`、`input-gate.js`、`background-blur.js`、`audio-monitor.js`、`media-devices.js`、`ptt-manager.js`、`ptt-utils.js`、`sound-effects.js`）、所有 UI 组件（`call-controls`、`call-widget`、`room-page`、`video-tile`、`voice-canvas`、`chat-panel`、设置弹窗、侧边栏）、所有初始化器、`live-rooms.js`，以及 UI 所消费的完整公开服务 API（`join/leave/toggleMute/toggleDeafen/toggleCamera/toggleScreenShare/attachStream/attachVideoStream/remoteStreams/remoteScreenAudioStreams/remoteStreamFor/connectionStateFor/setWatching/canPublishVideo/videoAllowedIn/setInputDevice/setOutputDevice/setVideoInputDevice/localStream/localVideoStream/localVideoKind/audioEnabled/deafened/ptt*`）。

## 4. 服务端改动

### 设置项（`config/settings.yml`，紧接在 TURN 配置块之后）

```yaml
live_livekit_url:            # wss://livekit.example.com — 为空表示不可用
  default: ""
live_livekit_api_key:
  default: ""
live_livekit_api_secret:
  default: ""
  secret: true
live_livekit_room_policy:
  default: "disabled"
  type: enum
  choices: [disabled, per_room, all_rooms]
  validator: "LiveLivekitPolicyValidator"
live_livekit_room_prefix:    # 覆盖 LiveKit 房间名命名空间前缀
  default: ""
live_livekit_mesh_fallback:  # 可选开启：空房间 + 令牌签发失败 → 锁定为 Mesh
  default: false
```

以上各项均不设置 `client: true`。`LiveLivekitPolicyValidator` 遵循核心 `lib/validators/*_validator.rb` 约定：除非 `live_livekit_url`（必须为 `ws://` 或 `wss://`）、`live_livekit_api_key` 和 `live_livekit_api_secret` 全部存在，否则拒绝切换到除 `disabled` 之外的任何策略，并针对每个缺失字段返回特定的本地化错误提示（`server.en.yml`）。管理员会在保存配置时即刻收到报错，而不是等到第一位用户加入房间时才失败。

`plugin.rb` 在 `live_public_access` 旁（`plugin.rb:90`）序列化一个 Site 属性：`live_livekit_per_room_available` = 已配置 **且** 策略 == `per_room`。该属性仅用于控制房间表单中的复选框显隐——客户端永远不需要知道策略枚举值本身。

### 新增：`lib/live/livekit.rb`

```ruby
module Live::Livekit
  def self.configured?         # url + key + secret 全部存在
  def self.available_for?(room) # configured? && (all_rooms || (per_room && room.livekit_enabled))
  def self.room_name(room)
    # 默认："#{RailsMultisite::ConnectionManagement.current_db}-r#{room.id}"
    # （使用房间 ID 而非 slug——slug 是可变的）；live_livekit_room_prefix 可覆盖数据库前缀部分
  end
  def self.mint_token(user:, room:, guardian:)  # 通过核心的 `jwt` gem 签发 HS256 JWT
end
```

令牌声明（Claims）—— 最小权限、显式声明：

- `iss`：api key，`sub`：`user.id.to_s`，`name`：username，`exp`：当前时间 + 10 分钟
- `video`：`room` = room_name，`roomJoin: true`，`canSubscribe: true`，`canPublish` = `guardian.can_speak_in_live_room?(room)`（`guardian_extension.rb:86–91`），`canPublishSources` = 始终包含 mic（当 `canPublish` 为真时）+ 仅当 `room.video_allowed?` 时包含 `camera`/`screen_share`/`screen_share_audio`，`canPublishData: false`，`canUpdateOwnMetadata: false`，并显式设置 `roomCreate: false`、`roomList: false`、`roomAdmin: false`、`roomRecord: false`、`recorder: false`、`hidden: false`。

泄露的令牌最多只能在 10 分钟内以单个用户身份加入单个房间。Guardian 仍是唯一权限裁决者：只有通过 `ensure_can_join_live_room!` 校验的用户才能获取令牌。`live_video_max_publishers` 仍在原处强制校验（`rooms_controller#state`，`rooms_controller.rb:207–210`）——它是基于花名册标记的门控，与传输方式无关。

### 传输模式锁定：`app/services/live/participant_tracker.rb`

（注意不是 `lib/live/` —— 该类位于 `app/services`，`KEY_NAMESPACE = "live:room"`，`SAFETY_TTL = 30.minutes` 在 `:5–7` 行。）

- 新增 Redis 键 `live:room:{id}:transport`；`pin_transport!(room_id, transport)` 使用 `SET NX`；并提供 `pinned_transport(room_id)` 和 `clear_transport_pin(room_id)`。
- TTL = `2 × SiteSetting.live_participant_ttl_seconds`（`settings.yml:19`，默认 30 秒），每次 `join`/`heartbeat` 时刷新——发生异常崩溃的房间会在约 60 秒内自愈，而不会一直锁死陈旧的传输模式。
- 当房间清空时显式清除：在 `rooms_controller#leave` 最后一人离开时清除，并由 `Jobs::PublishRoomParticipants`（`app/jobs/scheduled/publish_room_participants.rb`）作为兜底——该任务原本就会巡检最近活跃的房间，可顺便探测已清空的房间。房间清空清理还会尽力触发 `delete_room`（见下文）。

### `app/controllers/live/rooms_controller.rb`

- **`#join`**（`:95–128`）：在写入在线状态之前——`transport = pinned || (Livekit.available_for?(room) ? "livekit" : "mesh")`；将其锁定。响应新增 `transport:` 字段；若为 livekit，则额外包含 `livekit: { url:, token: }`。令牌签发失败的处理见第 7 节表格。
- **新增 `#livekit_token`**（`config/routes.rb` 中的 `POST rooms/:id/livekit_token`）：校验 `ensure_can_join_live_room!` + `RateLimiter.new(current_user, "live-livekit-token", 10, 1.minute)`（网络抖动重连属于合理的突发场景）。该接口**会自行重新写入在线状态并刷新元数据**（与 heartbeat 鉴权一致）——它绝不能要求 Redis 中必须已存在在线状态，因为它唯一的调用方正是断线重连阶梯，而重连往往发生在 30 秒在线状态 TTL 已经过期之后。若锁定标记已消失或已重新解析为 Mesh，则返回明确的 `410 Gone`（“房间实例已结束”）——客户端随之中止重连阶梯、干净退出并显示重新加入提示。
- **`#signal`**（`:254`）：当房间锁定的传输模式为 livekit 时返回 422（纵深防御）。
- **`#leave`**：当离开者是最后一名参与者时清除传输模式锁定。
- **`#kick`**（`:228`）：在原有广播之后，尽力调用 `RoomServiceClient.remove_participant`（捕获异常并记录日志）——客户端侧的 `kicked` 处理器（约 `:2047`）本就会强制离开；服务端调用则一并驱逐其媒体会话。
- **`#destroy`**：尽力调用 `delete_room`。

### `app/controllers/live/room_memberships_controller.rb`

在锁定为 LiveKit 的房间发生角色变更时，尽力调用 `RoomServiceClient.update_participant(permission: { can_publish: ... })`，使被提升为发言人的舞台听众无需重连即可发布音频（客户端收到 `ParticipantPermissionsChanged` → 调用 `refreshPublications()`）。若该调用失败，回退方案是客户端通过 `livekit_token` 重新获取令牌并重连。

### 新增：`lib/live/livekit/room_service_client.rb`（约 60 行）

使用短期 `roomAdmin` JWT Bearer 认证，通过核心 HTTP 惯例（`FinalDestination`/Excon）向 `/twirp/livekit.RoomService/*` 发送 Twirp-JSON POST 请求（`RemoveParticipant`、`UpdateParticipant`、`DeleteRoom`）。超时设为 2 秒并始终捕获异常：LiveKit 服务宕机绝不能导致 Discourse 请求失败。所有失败日志均以 `[live-livekit]` 为前缀。

### 管理后台：应急“结束实时通话”

管理操作（状态面板或管理房间列表）执行以下步骤：调用 `delete_room`、清除传输模式锁定，并遍历当前参与者 ID 向每位参与者发送**现有的单用户 `kicked` 消息**（`RoomBroadcaster#publish_kick`，`room_broadcaster.rb:69–75`）——客户端零改动，`#handleKicked` 本就会强制离开。之后重新加入的用户会按当前设置重新解析传输模式。同时提供 `rake live:clear_transport_pins` 以供紧急情况使用。

### 管理后台健康检查 / 诊断（独立 PR）

1. 修改 LiveKit 配置时入队一个一次性连通性探测任务，数秒内即可向管理员呈现结果，无需等到首位用户加入才暴露问题。
2. `GET /admin/plugins/live/livekit/status`（受 `AdminConstraint` 保护）返回：各项设置是否已填写的布尔值（绝不返回具体值）、令牌自签发检查、RoomService `list_rooms` 探测耗时与错误信息、`last_webhook_at`，以及当前已锁定为 LiveKit 的房间及其 Redis 在线状态与 LiveKit `list_participants` 的差异对比——这是排查“能连上但没媒体”或“幽灵参与者”工单的核心诊断视图。
3. 在 `admin/assets/javascripts/admin/components/live-dashboard.gjs` 中渲染为一张诊断卡片。
4. 编写请求测试断言 API Secret 绝不会出现在任何序列化器或状态接口负载中。

### 按房间策略界面

- 迁移：`add_column :live_rooms, :livekit_enabled, :boolean, default: false, null: false`（先加载 `.skills/discourse-migration`）。
- 在两处房间参数白名单中放行 `livekit_enabled`；仅向管理员在 `room_serializer.rb` 中暴露该字段。活跃房间实例当前锁定的传输模式绝不序列化下发——客户端仅在加入时获知。
- `components/live-room-form.gjs`：增加一个受 `Site.live_livekit_per_room_available` 控制的 FormKit 复选框（“使用媒体服务器（SFU）”）。陈旧表单边界情况：在管理员切换策略前打开的表单仍可能提交 `livekit_enabled` —— 这是无害的（解析器会在加入时重新核对策略）；编写请求测试验证当策略不再允许时，该属性会被接受但不起作用。

### Webhooks（可选，PR 8 —— 仅用于状态对账）

`POST /live/livekit/webhook`（引擎作用域内，跳过 CSRF 与登录校验），校验 `Authorization` JWT（HS256，使用 API Key/Secret）+ 请求体 SHA256 哈希。处理 `participant_left` **和** `participant_connection_aborted`，对 LiveKit 已知离线用户的 Redis 在线状态执行提前过期（沿用心跳 TTL 的同一移除路径）；`room_finished` 清除传输模式锁定。每次验证通过的 Webhook 会 `SETEX` 写入 `live:livekit:last_webhook_at` 供状态面板展示（过期仅显示警告，绝不报错）。绝不新建在线状态，绝不触碰 `Session` 表记录——`CloseOrphanedSessions` 在两种传输模式下始终作为正确性兜底任务运行。

## 5. 客户端改动

### 新增：`lib/live/livekit-session.js`（约 350 行）

每个活跃 LiveKit 房间对应一个实例，由服务持有，并沿用 `PeerManager` 风格的回调注入设计（从而易于单元测试）：

```js
export default class LivekitRoomSession {
  constructor({ roomId, currentUserId,
    loadSdk,            // async () => livekit-client 模块（测试时可注入替换）
    getLocalStream, getLocalVideoTrack, getLocalScreenAudioTrack,
    onTrack,            // → #registerRemoteTrack
    onParticipantGone,  // → #removeRemoteStream
    onDisconnected,     // (reason)
    onConnectionChange, // 递增 connectionRevision
    mintToken,          // async () => ({ url, token }) — POST livekit_token
  }) {}
  async connect(wsUrl, token)   // 导入 SDK，new Room({ adaptiveStream: false, dynacast: true })，连接并发布当前轨道
  async disconnect()
  async replaceAudioTrack(track)
  async syncLocalVideo(videoTrack, screenAudioTrack, kind)
  setVideoSubscriptionsEnabled(bool)   // + TrackPublished 处理器将其应用到后续新发布的轨道
  async refreshPublications()          // 角色变更后重新评估是否发布麦克风
  async reconnectWithToken()           // 重连阶梯：最多 3 次，带退避，每次调用 mintToken()
  static isBrowserSupported()          // SDK 兼容性检查；不支持时弹出本地化 Toast，而非晦涩的 SDK 报错
}
```

默认 `loadSdk`：
`import(getURL("/plugins/live/javascripts/livekit/livekit-client.mjs"))` —— 对 Mesh 房间绝不会求值加载。

**发布规则**
- 麦克风：`publishTrack(localStream.getAudioTracks()[0], { source: Microphone, dtx: true, red: true })`。处理管线输出的 AudioWorklet 目标轨道可干净地直接发布——LiveKit 接受任意 `MediaStreamTrack`。静音/PTT 依然直接翻转 `track.enabled`，无需修改。
- 摄像头：`{ source: Camera, simulcast: true, videoEncoding: <720p 预设, maxFramerate 24> }`；屏幕共享：`{ source: ScreenShare, simulcast: true, screenShareEncoding: <maxFramerate 15> }` —— 与当前约 `:1279–1287` 行设置的采集上限和 `contentHint` 保持一致，否则会回退使用 SDK 默认值。屏幕音频：`{ source: ScreenShareAudio }` + 128 kbps。
- 仅当用户拥有发言权限时才发布麦克风（舞台房间）——与 `#canSpeakInRoom`（约 `:335`）一致；服务端令牌授权无论如何都会强制约束。

**订阅/画质规则**（替代 Mesh 码率阶梯——不可跳过；在 `adaptiveStream: false` 下 SDK 默认所有订阅都拉取 HIGH 分层，这会导致大房间下行带宽相比 Mesh 的 400 kbps 阶梯出现严重倒退）：
- 屏幕共享订阅：`setVideoQuality(HIGH)`。
- 摄像头订阅：默认为 `MEDIUM`；当房间内活跃视频发布者超过 ~6 人时降为 `LOW`（与 Mesh 阶梯约 `:1462` 行使用相同阈值）。发布者数量变化时重新评估；服务层原本就已追踪 `videoPublisherCount(roomId)`。
- `setWatching(false)` 取消订阅摄像头/屏幕/屏幕音频发布；麦克风发布**始终**保持订阅。在未观看期间（`setWatching(false)`）后发布的轨道，必须通过 `TrackPublished` 处理器在初始时保持未订阅状态。

**断连处理**
- `DUPLICATE_IDENTITY`（同一用户在更新的标签页加入了同一房间）：**仅本地清理** —— 断开会话并清理客户端状态，显式**跳过 `DELETE /leave`**。如果这里调用常规 `leave()`，会误关闭*新*标签页的 `Session` 记录（其 ID 刚刚覆盖了 `metadata[:session_id]` —— `rooms_controller.rb:377–384`）、把用户从花名册踢出直到下次心跳，并清除其在线状态。实现为 `leave` 的一个选项（如 `leave(room, { skipServer: true })`）或专门的本地清理方法。单元测试必须断言不会发出任何 DELETE 请求。
- 其他终止原因 / 通话中途彻底断连：启动重连阶梯 —— 带退避最多重试 3 次，每次等待获取新的 `mintToken()`；若返回 `410 Gone` 则立即中止，执行本地清理并提示重新加入；重试耗尽后执行 `leave(room)` 并弹出提示。

### 修改：`app/services/live-webrtc.js`（约 200 行增量/守卫式改动）

1. 状态：`#roomTransports = new Map()`（`roomId` → 传输模式，未标记时默认为 `"mesh"`，使旧消息/测试/旧服务器表现完全一致）、`#livekitSessions = new Map()`、辅助方法 `#isMeshRoom(roomId)`。
2. `join(room)`（约 `:357`）：从 join 响应读取 `data.transport ?? "mesh"` 与 `data.livekit`。在采集麦克风并标记活跃（约 `:463`）之后，若为 livekit：执行 `LivekitRoomSession.isBrowserSupported()` 检查，实例化并调用 `connect(url, token)`。**一旦 connect 失败：在调用 `#handleJoinFailure(room.id)` 之前立即发出 `ajax(.../leave, { type: "DELETE" })`** —— 完全遵循约 `:431–437` 行麦克风失败路径的先例；否则用户会在花名册中幽灵滞留整个 TTL 时长，且 Session 记录会悬空。弹出区别于服务端签发失败文案的独立本地化 Toast（“你的网络无法连接实时服务器”）并打印 `[live-livekit]` 控制台日志。**客户端绝不回退到 Mesh** —— 其他客户端可能连接 SFU 正常，回退会导致后续加入分裂。
3. `#processRoomMessage`（约 `:1735`）：`signal` 分支对 LiveKit 房间提前返回。
4. `#handleParticipants`（约 `:1941`）：将对端创建/销毁代码块以及 pending presence 机制限定为仅 Mesh 执行。花名册同步、加入/离开音效、`#syncRemoteVideoTracks`、`#syncVideoSenders` 保持共用。**LiveKit 幽灵参与者清理规则**：对于 LiveKit 房间，花名册对比还必须对已不在花名册中的身份清除媒体注册表条目（调用 `#removeRemoteStream` 并取消订阅）——Mesh 靠销毁对端连接天然具备此效果；若缺少这一步，被踢出花名册的参与者（心跳 TTL 过期或 `RemoveParticipant` 调用失败）就会一直持续出声，因为 `voice-canvas` 会播放 `remoteStreams` 中的每一条流。
5. `#handleRoleChange`（约 `:2090`）：Mesh → 沿用 `#reconnectAllPeers`；LiveKit → 按新角色获取/释放麦克风并调用 `session.refreshPublications()`。
6. `#replaceTrackOnAllPeers`（约 `:2630`）：在开头先向 `#livekitSessions` 分发扇出；现有的 sender 循环对 LiveKit 房间自然为空操作。
7. `#syncVideoSenders`（约 `:1414`） / `#broadcastVideoState`（约 `:1542`）：LiveKit 房间委托给 `session.syncLocalVideo(...)`；`POST /state` 状态广播在两种传输模式下保持一致。
8. `setWatching`（约 `:1141`）：在现有 POST 请求之后，对 LiveKit 房间调用 `session.setVideoSubscriptionsEnabled(watching)`。
9. `leave`（约 `:512`） / `#teardownRoom`（约 `:1704`）：断开并删除会话；支持 `skipServer` 仅本地清理变体。
10. 入站接线：将 session 回调绑定到 `#registerRemoteTrack` / `#removeRemoteStream`，与 `PeerManager` 的绑定方式完全相同（约 `:137–141`）；接入断连原因处理器。

**保持零修改的部分**：`#handleSignal`、glare/ufrag 逻辑、`#createAndOfferPeer`、`#shouldEngagePeer`、`iceServers`、PeerManager/SignalingManager 构造、整套本地音视频采集与处理管线、远端流注册表内部逻辑、挂载/音量/拒听/PTT/空闲检测/音频监视器代码。

### 新增：内置 SDK 与构建脚本

- `public/javascripts/livekit/livekit-client.mjs` —— 固定版本 `livekit-client` v2.x 的单文件 ESM 打包产物，由新增脚本 `scripts/build-livekit-bundle.sh`（使用 esbuild 或 webpack —— webpack 已在 devDependency 中）构建并提交入库，与 `dtln-worklet.js` 完全相同。
- `package.json`：将 `livekit-client` 仅作为 **devDependency**（仅作为构建时输入，绝不进入应用依赖图），并添加 `build:livekit` 脚本。
- CI grep 守卫检查：`assets/` 目录下任何位置不得静态导入 `public/javascripts/livekit/` —— 把“P2P 路径零 LiveKit 字节”从代码评审时的口头承诺变成回归测试强制校验的不变量。

## 6. 传输模式解析

仅在服务端、于加入时决定：

```
pinned = redis GET live:room:{id}:transport
if pinned                                        → 使用 pinned
elsif Livekit.available_for?(room)               → "livekit"，写入锁定
else                                             → "mesh"，写入锁定
```

- **所有参与者共用同一传输模式** —— 由锁定键保证；首位之后加入的参与者直接忽略当前设置。不存在客户端选择，绝不出现混合房间。
- **配置变更仅影响下一次房间实例**（在房间清空 / 锁定过期后的首次加入生效）。正在进行的通话绝不会迁移或分裂。设置项说明文案中需明确告知这一点。应急开关：管理后台“结束实时通话”、`rake live:clear_transport_pins`。

## 7. 故障模式策略

| # | 故障场景 | 系统行为 |
|---|---|---|
| a | 令牌签发失败，房间**为空** | 加入失败：弹出专用本地化 Toast（“实时服务器不可用——请联系管理员”）、记录 `[live-livekit]` 日志、状态面板标红。如果开启了 `live_livekit_mesh_fallback`（默认关闭的可选项——静默降级会对运维隐藏故障）**且房间为空**，则将该次通话锁定为 Mesh 并继续加入。 |
| b | 令牌签发失败，房间**已有人在 LiveKit 上通话** | 加入失败并弹出相同 Toast。绝不回退——回退会分裂通话。 |
| c | 通话途中 SFU 短暂抖动 | SDK 自动恢复；整个过程中心跳保持在线状态/会话/徽章完全不受影响。 |
| d | 通话途中 SFU 彻底宕机 | 重连阶梯：通过 `livekit_token` 带退避重新拉取令牌重试 3 次；全部失败后执行 `leave()` 并弹出提示。 |
| e | Webhook 无法送达 | 对正确性零影响；状态面板仅将陈旧的 `last_webhook_at` 标为警告。 |
| f | 令牌签发成功但**客户端**无法连通 SFU（企业防火墙拦截 WSS/UDP —— 企业环境最常见故障） | 弹出专门提示（“你的网络无法连接实时服务器”）、立即发出 `DELETE /leave` 清理、打印 `[live-livekit]` 控制台日志。**即使开启了 (a) 中的回退设置也绝不回退 Mesh** —— 其他客户端可能可以正常连接 SFU。 |
| g | 锁定键为 livekit，但配置被删了一半 | 与 (a)/(b) 相同——返回 503 及明确错误；第 4 节的校验器使该状态很难出现。 |
| h | 重连阶梯发现锁定已消失/重新解析（客户端休眠期间旧通话实例已结束） | `livekit_token` 返回 `410 Gone`；客户端中止阶梯、执行本地清理并提示重新加入。 |

## 8. 功能特性保持矩阵

| 功能特性 | Mesh 实现机制 | LiveKit 下的行为 | 改动量 |
|---|---|---|---|
| 静音（Mute） | `track.enabled` + `/state` 元数据 | 完全一致（经 SFU 发送 DTX 静音帧） | 无 |
| 拒听（Deafen） | 所有播放元素设置 `muted` + 强制静音麦克风 | 完全一致——复用同一批服务持有的播放元素 | 无 |
| PTT / 输入门限 | 翻转 `track.enabled`（约 `:2767`）；WebAudio 门限 → `#replaceTrackOnAllPeers` | 完全一致；仅扩展扇出目标 | 1 处分支 |
| DTLN 降噪 | Worklet 管线 → 新音轨 → `#replaceTrackOnAllPeers` | 同一管线；调用 `replaceAudioTrack` | 同一分支 |
| 麦克风/输出设备切换 | 重新 gUM → replaceTrack / 对元素调用 `setSinkId` | 一致；输出路径零改动 | 同一分支 |
| 背景模糊 / 摄像头切换 | Canvas `captureStream()` → `localVideoStream` → `#syncVideoSenders` | 同一处理后轨道经 `publishTrack` 发布 | `syncLocalVideo` |
| 视频开关 + 发布者上限 | `/state` 标记 + 控制器人数上限 | 完全一致的标记与上限；令牌按 `video_allowed?` 授权摄像头 | `syncLocalVideo` |
| 屏幕共享 + 屏幕音频 | 预协商的第 2 个 transceiver；裸音轨约定（约 `:2414`） | `ScreenShare(+Audio)` 源类型；空 `streams` 参数保留原约定 | 仅会话层 |
| `setWatching` 接收门控 | 发送端按对端 `replaceTrack` + 码率阶梯 | 订阅端 `setSubscribed` + 显式分层选择（第 5 节） | `setVideoSubscriptionsEnabled` |
| 说话指示器 | 注册表媒体流上的 `AudioMonitor` AnalyserNode | 完全一致（有意不使用 LiveKit `ActiveSpeakersChanged`——保持单一代码路径） | 无 |
| 单用户音量/静音 | 元素 `volume`/`muted` 映射 | 完全一致 | 无 |
| 提示音 / 自动播放恢复 | 由花名册变化差值驱动 | 完全一致（双方花名册均来自 MessageBus） | 无 |
| 空闲/AFK/自动状态 | IdleTracker + 心跳搭车上报 | 完全一致 | 无 |
| 舞台房间 | 对等连接规则 + `/state` 取消静音校验 | 令牌 `canPublish` + 相同的 `/state` 校验；晋升 → `UpdateParticipant` + `refreshPublications` | 角色分支 |
| 踢出（Kick） | `kicked` MessageBus → 客户端离开 | 相同机制 + 尽力调用 `RemoveParticipant` | 服务端调用 |
| 断线重连 | PeerManager 重启/退避/ICE 重启 | SDK 自动恢复 → 重连阶梯（第 7d 节） | 会话层 |
| 多标签页同时加入 | 行为未明确定义（Mesh 中同 userId 对等连接冲突） | 确定性行为：`DUPLICATE_IDENTITY` 通过**仅本地**清理优雅下线旧标签页。属于明确改进，带单元测试 | 处理器 |
| 会话/徽章/共同在线/统计/用户状态 | REST + 定时任务 | **完全一致——传输层绝不触碰这些模块** | 无 |
| 匿名用户浏览目录 | MessageBus + 序列化器 | 完全一致（匿名用户永不获得令牌） | 无 |

## 9. 分阶段实现计划（按 PR 拆分，可独立交付）

实施顺序：1 → 2 → 3 严格串行；完成 3 后 4/5/6 可并行；最后执行 7/8/9。每次改动运行 `bin/lint --fix`；JS 测试通过 CI 运行。

**PR 1 —— 仅打通 P2P 接缝标记（零行为变更）。**
`live-webrtc.js`：`#roomTransports`/`#isMeshRoom` 默认走 Mesh；给 `#handleParticipants` 中的对端建连块、`signal` 分发以及 `#handleRoleChange` 中的重建加上守卫；在 `join` 中读取 `data.transport ?? "mesh"`。`rooms_controller.rb`：join 响应新增 `transport: "mesh"`。
*验收标准*：现有全部 JS 测试（`live-webrtc-test.js`、`peer-manager-test.js`、`signaling-test.js`）、集成 `.gjs` 测试及系统测试**无需修改**即可全部通过；diff 中不得删除任何 Mesh 逻辑。

**PR 2 —— 服务端：设置、校验器、解析器、令牌、传输锁定。**
`settings.yml` + 语言文件、`lib/validators/live_livekit_policy_validator.rb`、`lib/live/livekit.rb`、`app/services/live/participant_tracker.rb` 中的锁定辅助方法、`rooms_controller.rb`（模式解析、join 负载、带在线状态补写/限流/410 语义的 `livekit_token`、signal 守卫、最后一人离开清除锁定）、`Jobs::PublishRoomParticipants` 兜底、`config/routes.rb`、`plugin.rb` Site 属性、请求测试。
*验收标准*：未配置 LiveKit 时，join 响应除增加 `transport: "mesh"` 外逐字节完全一致。覆盖 `guardian × room_type × video` 矩阵验证令牌解析出的完整第 4 节声明集（舞台听众 → `canPublish: false`；关闭视频的房间 → 无摄像头源权限；匿名用户 → 无签发令牌路径）。锁定键生命周期测试：首次加入写入（并发下 NX 原子互斥）、修改配置期间保持不变、清空后删除、崩溃约 60 秒后过期、`livekit_token` 可在无在线状态时工作并在锁定消失后返回 410。签发失败遵循第 7a/b 节及 `mesh_fallback` 设置。Secret 绝不出现在任何响应负载中。

**PR 3 —— 客户端：内置 SDK + LivekitRoomSession，纯音频通话。**
`scripts/build-livekit-bundle.sh`、提交打包产物、`package.json` devDep、`lib/live/livekit-session.js`、`live-webrtc.js`（带失败时 `DELETE /leave` 的 join/connect 路径、`#replaceTrackOnAllPeers` 扇出、带 `skipServer` 的 leave/teardown、断连原因处理、幽灵参与者花名册清理规则），以及通过 `loadSdk` 注入模拟 SDK 的单元测试。
*验收标准*：Mesh 测试零改动且全绿。LiveKit 单元测试证明：Mesh 房间绝不加载 SDK（对 `loadSdk` 做 spy 断言）；加入后发布麦克风；降噪切换 → `replaceAudioTrack`；`TrackSubscribed` 以数字 `userId` 键填充 `remoteStreams`/`remoteStreamFor`；保留屏幕音频约定；`DUPLICATE_IDENTITY` → 仅本地清理**且不发出 DELETE /leave**；建连失败 → 发出 `DELETE /leave` 并走 join 失败路径；花名册逐出成员时立即丢弃其媒体流；遇到 410 时中止重连阶梯。就位静态导入的 CI grep 守卫。

**PR 4 —— 客户端：视频、屏幕共享、观看门控、画质、角色变更。**
`livekit-session.js`（`syncLocalVideo`、`setVideoSubscriptionsEnabled` + `TrackPublished` 延迟发布处理、订阅端分层选择、发布编码预设、`refreshPublications`），服务分支（`#syncVideoSenders`/`#broadcastVideoState`/`setWatching`/`#handleRoleChange`）。
*验收标准*：开关摄像头时以 simulcast + 编码预设发布，并像 Mesh 一样 POST `/state`；屏幕共享进入 `remoteScreenAudioStreams`；`setWatching(false)` 取消订阅，且此后新发布的摄像头在 `setWatching(true)` 前保持未订阅；分层选择：>6 位发布者时摄像头选 `LOW`、屏幕共享保持 `HIGH`；角色晋升后无需重连即可发布麦克风。Mesh 视频测试零改动。

**PR 5 —— 服务端：管理操作与生命周期同步。**
`lib/live/livekit/room_service_client.rb`（3 个 Twirp 调用）、`rooms_controller#kick`/`#destroy`、`room_memberships_controller.rb`、管理后台“结束实时通话”操作（逐用户 `publish_kick` 循环 + `delete_room` + 清除锁定）、`rake live:clear_transport_pins`、WebMock 测试。
*验收标准*：在锁定为 LiveKit 的房间中执行踢人/角色变更/销毁房间时触发对应的 Twirp 调用；LiveKit 宕机绝不会导致 Discourse 请求失败；Mesh 房间不产生任何 HTTP 调用；结束实时通话仅使用现有客户端消息类型即可清空房间。

**PR 6 —— 按房间策略界面。**
数据库迁移（先加载 `.skills/discourse-migration`）、`room.rb`、序列化器、两处参数白名单、受 `Site.live_livekit_per_room_available` 门控的 `live-room-form.gjs` FormKit 复选框、语言文件。
*验收标准*：仅当已配置且策略为 `per_room` 时复选框可见；通话中途切换不影响当前通话实例（锁定优先测试）；策略变更后提交陈旧表单可被接受但保持惰性无效果；纯 Mesh 部署下表单无任何变化。

**PR 7 —— 真实 LiveKit 测试、文档与运维手册。**
`spec/system/live_livekit_spec.rb`（镜像 `live_live_rooms_spec.rb` 的双浏览器摄像头流程，受 `ENV["LIVE_LIVEKIT_TEST_URL"]` 门控，文档展示 `docker run livekit/livekit-server --dev`）；验证 `live_fake_media.rb` 模拟媒体满足 SDK 要求（预期无需改动——`livekit-client` 本就使用 `navigator.mediaDevices` 且我们自行发布轨道）；更新 `docs/local-fake-participants.md`、`README.md`、`ARCHITECTURE.md`；将第 10 节运维手册整理为正式运维文档（包含 CSP 说明）；Safari + iOS/Android 手动检查清单（加入、听音、发摄像头、收屏幕共享、切后台重连——`livekit-client` 存在真实平台差异：Safari 上的 H.264 与 VP8 simulcast、自动播放策略与服务持有媒体元素的交互）；将 `isBrowserSupported()` 守卫接入本地化 Toast；外部仓库 live-bots README PR（WSS/UDP 出站说明；Mesh 下的“每房间 ≥2 个机器人”变通方式不再适用于 LiveKit 房间）。
*验收标准*：本地针对开发容器运行门控系统测试全绿；未设置环境变量时常规 CI 不受影响。

**PR 8（可选）—— Webhook 状态对账。** 按第 4 节实现控制器 + 路由 + 验签器 + 测试。*验收标准*：签名/请求体哈希拒绝路径；`participant_left`/`participant_connection_aborted` 提前过期陈旧在线状态；`room_finished` 清除锁定；`last_webhook_at` 新鲜度标记；除现有 TTL 行为外不影响 Session 表记录。

**PR 9（可选）—— 管理后台健康面板。** 按第 4 节实现探测任务、状态接口、仪表盘卡片、`[live-livekit]` 日志审计、secret 永不序列化测试。

## 10. 企业部署运维手册（草纲 —— 完整版在 PR 7 交付）

1. 资源配置：2–4 核已足够（音频约每核数百人，720p 约每核 ~100 路轨道）。运行 `livekit/livekit-server`（Docker 或二进制），配置一对 `key: secret` API 凭据、在 NAT 后设置 `use_external_ip: true`，若部署了 PR 8 则配置 `webhook.urls: [https://forum.example/live/livekit/webhook]`。单节点即可——无需 Redis；每个房间只需能容纳在单台节点上。
2. 网络：反向代理（WebSocket Upgrade + 长超时）→ 7880 端口暴露为 `wss://livekit.example.com`；放行 7881/TCP（ICE-TCP 回退）与 UDP 端口范围；可选在 443/TLS 启用内置 TURN（需独立域名和证书）。典型故障：“连上但没声音画面” = 漏配 `use_external_ip` 或 UDP 被防火墙拦截——优先检查。如果 **Discourse** 前方代理启用了 CSP，则 `connect-src` 必须包含 LiveKit wss 主机（Discourse 核心目前自身不输出 `connect-src`——但参见风险 8）。
3. Discourse：配置 `live_livekit_url` / `_api_key` / `_api_secret`；选择 `live_livekit_room_policy`。Mesh 房间继续沿用现有的 STUN/TURN 设置。
4. 验证：查看 PR 9 状态面板，或从两个网络加入一个 LiveKit 房间，确认 join 响应包含 `transport: "livekit"` 且 `chrome://webrtc-internals` 中仅有一条连往 SFU 的 PeerConnection。
5. 运维：设置变更对下一次房间实例生效；可通过“结束实时通话”或 `rake live:clear_transport_pins` 强制切换活跃房间。若 SFU 在通话中途宕机，客户端会执行重连阶梯；在线状态和统计分析持续正常（心跳走 Discourse 侧）。
6. 多站点/共享集群：每个站点使用独立 API 密钥对；在 LiveKit 配置中列出各站点的 Webhook URL；房间名默认带有数据库名前缀作为纵深防御。
7. 升级：客户端 SDK bundle 锁定在仓库内（通过 `build:livekit` 升级）；在 README 中记录已测试的服务端版本范围。

## 11. 风险

1. **内置 SDK 与服务端协议漂移** —— 锁定版本并记录经测试的服务端范围；通过构建脚本一键升级提交即可。
2. **经 SFU 的 `track.enabled` 静音方式** —— 静音帧仍会消耗极少量上行带宽（经过 DTX 抑制）。为保持路径一致予以接受；未来可在同一接缝后改为 SFU 侧 `setMuted` 优化。
3. **观看者门控语义变化** —— Mesh 在发布端门控（无观看者时发布端零开销）；LiveKit 则无论有无观看者都发布一次。发布端上行恒定（这正是 SFU 的意义），但 `live_video_max_publishers` 的提示文案（“会增加所有人的 CPU 开销”）对 LiveKit 房间不准确——在 PR 7 中调整语言文案。
4. **角色变更权限竞态** —— 如果 `UpdateParticipant` 失败而客户端在重新签发令牌前就发布流，SFU 会拒绝发布。缓解措施：`refreshPublications` 在 `reconnectWithToken` 后重试；`/state` 取消静音规则依然把守花名册标记。
5. **`connectionStateFor` 保真度** —— LiveKit 的 `Reconnecting` 不会呈现为 `"connecting"`（Mesh 同样不逐对端暴露重连状态——行为持平，不算回归）。列为后续优化候选。
6. **锁定 LiveKit 且配置损坏 = 设计上即不可加入房间** —— 绝不分裂房间；通过校验器、运维手册及明确的报错文案缓解。
7. **LiveKit 下的多标签页行为变化**（旧标签页会确定性地被踢下线）—— 相比 Mesh 下未定义的冲突行为是一次改进，但需写明文档并保留仅本地清理的单元测试。
8. **核心 CSP 路线图** —— Discourse 核心计划将 `connect_src` 提升为可扩展的默认指令（`lib/content_security_policy/builder.rb` 目前对插件扩展 `connect_src` 为空操作）。一旦核心落地该变更，本插件必须为配置的 `live_livekit_url` 主机注册 CSP 扩展，否则核心升级后所有 LiveKit 部署都会失效。持续跟踪此事：现在跟进成本极低，事后排查代价高昂。

## 12. 待定产品问题

1. 当 `live_video_enabled` 关闭时，`all_rooms` 是否也应覆盖纯音频房间？按设计应当覆盖——纯音频是 LiveKit 负载最轻的场景。
2. 未来是否在 LiveKit 房间中采用 `ActiveSpeakersChanged` 驱动说话指示器（在大房间中省去 N 个 AudioContext）？暂缓——这会使指示器代码路径分叉。
3. Egress/HLS “广播舞台”—— 现在确认好房间命名方案（`{db}-r{id}`），以便后续 Egress 可直接索引。
4. SFU 规模下的 `live-bots`：单个机器人就会向 SFU 发送流量（Mesh 下的“≥2 个机器人”变通做法在 SFU 下已不再需要）——是否要缩减 LiveKit 演示房间的机器人数量？
