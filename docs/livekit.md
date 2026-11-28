# LiveKit 媒体服务器（SFU）—— 部署与运维

默认情况下，Live 以纯点对点（P2P）Mesh 模式运行通话：每位参与者向其他所有参与者发送媒体流，不经过 Discourse 服务器。对于小型房间和零基础设施部署而言，这是最合适的默认模式；但上行带宽会随房间人数增长，因此大型房间和多人同时开启视频最终会触及浏览器和网络极限。

需要支持更大规模通话的站点可以自行部署 [LiveKit](https://livekit.io) 服务器，并将插件指向该服务器。通过 LiveKit 路由的房间只需向 SFU 发布**一次**轨道，再由 SFU 分发给各订阅者——无论房间内有多少人，发布者的上行带宽均保持恒定。对于真人参与者而言，其余所有功能（在线状态、会话、徽章、管理统计、花名册界面、静音/拒听、按键通话、降噪、背景模糊）在两种传输模式下表现完全一致。

本文档是运维指南，涵盖资源配置、网络设置、Discourse 配置、部署验证及日常运维。架构设计本身请参阅 [roadmap/livekit-sfu.md](./roadmap/livekit-sfu.md)。

## 房间如何选择传输模式

- 由**服务端**在首位参与者加入时决定传输模式，并在该次通话的整个生命周期内锁定（存储于 Redis）。同一场通话中的所有成员始终使用同一传输模式，不存在混合传输的房间，也不提供客户端侧选择。
- `live_pro_livekit_room_policy` 控制解析策略：`disabled`（默认，全部使用 Mesh）、`per_room`（房间在表单中通过复选框单独启用），或 `all_rooms`（全部使用 LiveKit）。
- **修改设置绝不会影响正在进行中的通话。** 房间会在下一次通话开始时（即房间彻底清空之后）切换传输模式。如需强制立即切换，请参阅[应急开关](#运维操作)。

## 部署 LiveKit 服务器

一台配置适中的虚拟机即可满足大多数社区需求：2–4 核 CPU 对绝大多数社区已绰绰有余（音频大约每核支持数百名参与者；720p 视频大约每核支持约 100 路轨道）。使用开源的 `livekit/livekit-server`（Docker 或单个 Go 二进制文件）运行，并配置以下要点：

- 一对 `key: secret` API 凭据（可使用 `livekit-server generate-keys` 生成）；
- 当服务器位于 NAT 后方时（云虚拟机几乎都是如此），设置 `use_external_ip: true`；
- 单节点即可——无需 Redis，只要单个房间能容纳在单台节点上即可；
- 可选配置：将 [Webhook 回调](#webhook-对账可选)指回论坛：

  ```yaml
  webhook:
    api_key: <与上方相同的 API key>
    urls:
      - https://forum.example/live-pro/livekit/webhook
  ```

## 网络配置

1. 在 LiveKit 的 HTTP/信令端口 `7880` 前放置反向代理（支持 WebSocket Upgrade 且配置较长超时时间），对外暴露为 `wss://livekit.example.com`。
2. 将 **7881/TCP**（ICE over TCP 回退端口）以及 **UDP 端口范围**（默认 `50000–60000`，可配置）直接放行到 LiveKit 宿主机——媒体流量**不**经过反向代理。
3. 可选：为所在网络屏蔽了其他所有端口的客户端启用 LiveKit 内置的 `443/TLS` TURN 服务（需配置独立域名与证书）。

**最常见的故障是“能连上但没有音视频媒体”**：通过反向代理的 wss 信令正常，但 RTP 媒体流无法互通。请优先检查 `use_external_ip` 配置以及 UDP 端口范围/防火墙规则——这几乎总是根本原因。

### 内容安全策略（CSP）

浏览器会通过 WebSocket 连接到 LiveKit 主机。Discourse 核心目前自身不会下发 `connect-src` 指令，因此标准安装无需额外配置。但如果 **Discourse** 前方的反向代理强制下发了包含 `connect-src` 的 CSP 策略，则必须将 LiveKit 的 `wss` 主机加入其中，否则每次加入房间都会因控制台报 CSP 违规而失败。（如果未来 Discourse 核心开始默认下发 `connect-src`，本插件将需要为已配置的主机注册 CSP 扩展——该风险已记录在路线图中。）

## Discourse 配置

| 设置项 | 值 / 说明 |
| --- | --- |
| `live_pro_livekit_url` | `wss://livekit.example.com`（纯 HTTP 测试环境可用 `ws://`） |
| `live_pro_livekit_api_key` | API Key |
| `live_pro_livekit_api_secret` | API Secret |
| `live_pro_livekit_room_policy` | `per_room` 或 `all_rooms` |
| `live_pro_livekit_room_prefix` | `live-pro-<site>-r<room-id>` 命名空间中的站点部分；默认使用数据库名称 |
| `live_pro_livekit_mesh_fallback` | 可选开启：当无法签发令牌且房间当前为空时，回退以 Mesh 模式启动，而不是让加入失败。默认关闭——静默降级会掩盖服务故障 |

策略设置项会在切换离开 `disabled` 前校验 URL、Key 和 Secret 是否均已填写，因此配置错误会在保存设置时立即报错，而不会等到用户首次加入时才暴露。这些设置项均不会下发给客户端；仅当房间实际解析为使用 LiveKit 时，服务器才会在 join 响应中向浏览器返回服务器 URL 以及一个短期（10 分钟）、仅限单房间单用户的访问令牌。

Mesh 房间将继续使用现有的 `live_pro_stun_servers` / `live_pro_turn_servers` 设置；LiveKit 自带 ICE/TURN 机制，会忽略这两项配置。

当策略设为 `per_room` 时，房间创建者与管理员会在房间表单中看到“使用媒体服务器（SFU）”复选框。切换该选项仅影响该房间的下一次通话，绝不会影响正在进行中的通话。

## 使用 LiveKit Cloud 录制到 S3

LiveKit Cloud 负责运行录制器（Egress），但每次录制请求都必须指定文件的存储位置。Live 支持通过以下设置配置专用的 S3 存储桶。这些设置独立于 Discourse 自身的上传和备份存储配置。

1. 创建一个用于存放录制的 S3 存储桶，并创建有权向录制前缀写入对象的访问凭据。请保持存储桶为私有状态，除非你有意允许任何拿到录制 URL 的人都能读取该文件。
2. 将 `live_pro_livekit_url` 配置为项目的 `wss://` 地址，并设置对应的 API Key 与 Secret。
3. 在 Discourse 站点设置中配置以下各项，并将存储桶名称放到最后保存：

   | 设置项 | 值 / 说明 |
   | --- | --- |
   | `live_pro_livekit_recording_s3_region` | 录制存储桶所在的 AWS 区域 |
   | `live_pro_livekit_recording_s3_access_key_id` | 专用录制 Access Key |
   | `live_pro_livekit_recording_s3_secret_access_key` | 专用录制 Secret Key |
   | `live_pro_livekit_recording_s3_endpoint` | 使用 AWS S3 时留空；使用 S3 兼容存储时填写 HTTPS 源地址 |
   | `live_pro_livekit_recording_s3_bucket` | 仅填写存储桶名称，不要包含文件夹前缀 |
   | `live_pro_livekit_recording_filepath` | `live-pro/` 内部的对象键模板，默认为 `{room_name}-{utc}` |

4. 开启 `live_pro_livekit_recording_enabled`，并在通过 LiveKit 路由的房间中发起录制。Egress 会自动添加文件扩展名，Live 会为对象键追加随机后缀。

每次发起录制请求时，录制凭据都会通过 HTTPS 发送给所配置的 LiveKit 服务器；不会向参与者下发任何 S3 凭据。`endpoint` 选项对 S3 兼容服务商使用路径风格（path-style）寻址。

录制完成后，Live 会向发起人发送一条包含 LiveKit 返回位置的站内私信（PM）。**该位置不是带签名的下载链接。** 对于私有存储桶，管理员必须通过经过身份验证的 S3 访问方式取回文件；仅靠私信中的链接无法获得访问权限。Discourse 的安全上传（secure-upload）规则不适用于这些外部录制文件。

若录制存储桶留空，则会保留自建 Egress 自身的存储配置。但在 LiveKit Cloud 上，若只指定文件路径而未提供存储目标，可能会报 `request has missing or invalid field: output` 失败。请配置上述专用 S3 设置以解决该错误；仅修改 filepath 无法解决此问题。

参阅 [LiveKit 输出与存储文档](https://docs.livekit.io/transport/media/ingress-egress/egress/outputs/)。

## 验证部署

1. 从两个不同的网络加入同一个通过 LiveKit 路由的房间，确认双方可以互相听到声音并看到摄像头画面。
2. 在 `chrome://webrtc-internals` 中，LiveKit 通话只会显示**一条**连接到 SFU 主机的 `PeerConnection`（而 Mesh 通话会为每位参与者显示一条）。
3. 浏览器开发者工具中 `POST /live-pro/rooms/:id/join` 的响应体包含 `"transport": "livekit"`。
4. 如需在开发机上执行自动化端到端验证，请参阅[本地测试与门控系统测试](#本地测试与门控系统测试)。

如果加入失败并提示“Live server unavailable”（实时服务器不可用），说明服务端签发令牌被拒（Key/Secret 错误或配置未完整填写）——请查看 `/logs` 中以 `[live-pro-livekit]` 为前缀的日志条目。如果加入失败并提示“Your network cannot reach the live server”（你的网络无法连接实时服务器），说明令牌签发成功，但**客户端**无法连通 SFU（常见原因是企业防火墙拦截了 WSS/UDP）——系统有意绝不回退到 Mesh，因为其他参与者可能可以正常连接 SFU，且同一个房间绝不能在两种传输模式间分裂。

## 运维操作

- **设置变更**（URL、密钥、策略）对每个房间的下一次通话生效。正在进行中的通话会保持已锁定的传输模式，直到房间清空。
- **结束正在进行的通话**：管理员可在 **管理 → 插件 → Live**（房间列表中的“End call / 结束通话”操作）强制结束任意房间的通话。该操作会踢出所有参与者、删除对应的 LiveKit 房间并清除传输模式锁定标记，使下一次加入按当前设置重新解析。
- **应急开关**：
  - `rake live:clear_transport_pins` 会一次性清除所有已锁定的传输模式（各房间会在下次加入时重新解析；当前通话中的用户不会被断开，因此对于有人的房间建议优先使用“End call”）。
  - 将策略改回 `disabled` 会立即阻止新建 LiveKit 通话；已在进行中的通话会在 LiveKit 上正常结束。
- **通话途中 SFU 故障**：面对短暂网络波动，客户端会通过 SDK 的自动恢复机制平稳渡过；发生彻底断连时，客户端会使用新令牌重试三次，随后弹出提示并离开房间。整个过程中在线状态、会话记录与统计数据均不受影响——它们走的是 Discourse 心跳，而非媒体通道。
- **踢人、角色变更、删除房间** 会尽最大努力（best-effort）同步至 LiveKit；即使 LiveKit 处于宕机状态，也不会导致 Discourse 请求失败（无论如何客户端侧的强制限制依然生效）。

## Webhook 对账（可选）

在 LiveKit 服务器上配置好 `webhook.urls` 后（参见[部署 LiveKit 服务器](#部署-livekit-服务器)），插件会在 `POST /live-pro/livekit/webhook` 接收带签名的 Webhook 投递，并将其作为**仅用于状态对账的兜底机制**：

- `participant_left` / `participant_connection_aborted` 会提前使该参与者的在线状态失效，因此连接意外中断的用户会在几秒内从花名册中移除，而不必等到心跳 TTL 超时。
- `room_finished` 会清除房间的传输模式锁定，从而让下一次通话立即按当前设置重新解析传输模式。

对于真人参与者，Webhook 绝不会*创建*在线状态，也不会触及会话统计——在两种传输模式下，这些数据始终由 Discourse 心跳驱动。如果 Webhook 未能送达（例如防火墙拦截、URL 配错），系统功能不会损坏；只是内置的 TTL 需要稍多几秒才能收敛，因此若看到投递标记陈旧，应将其视为告警而非故障。

经授权的外部 Agent 拥有独立的生命周期：由服务方连接事件和状态对账来维护其在线状态，而准入控制、邀请与移除仍由 Discourse 主导。Agent 不会生成真人会话统计数据。接口契约与实现清单见 [外部 Agent 参与](./roadmap/agent-participation.md)。

Webhook 投递通过 LiveKit 使用 API Secret 签发的 `Authorization` JWT 进行鉴权，其中包含请求体的哈希值——无需配置额外的共享密钥。被拒绝的投递会记录在 `/logs` 中，前缀为 `[live-pro-livekit]`。

## 多站点 / 共享集群

- 为每个站点分配一对独立的 API 密钥。
- 房间名默认以站点的数据库名称作为命名空间前缀（`{db}-r{room_id}`），因此共用同一台 LiveKit 服务器的多个站点不会发生冲突；`live_pro_livekit_room_prefix` 可覆盖其中的站点部分，而 `live-pro-` 前缀始终保留。
- 在共享场景下 Webhook 仅部分适用：LiveKit 使用单个 `webhook.api_key` 为所有投递签名，因此当各站点使用各自独立密钥对时，只有拥有该密钥的站点能验签通过——其余站点会安全拒绝（返回 403）并回退依赖心跳 TTL。验签通过的站点也会忽略不属于自身名称前缀的房间事件。

## 升级

客户端 SDK 是打包内置在本仓库中的固定版本 `livekit-client`（`livekit/livekit-client.js`，随 `discourse_voice_assets` gem 发布，可通过其 `scripts/build-livekit-bundle.sh` 重新构建）。同一主版本内的服务端升级通常是安全的；升级内置 SDK 时，请针对目标部署的服务端版本重新运行下方的门控系统测试与手动检查清单。

## 本地测试与门控系统测试

启动一个临时开发服务器（API Key 为 `devkey`，Secret 为 `secret`）：

```bash
docker run --rm -p 7880:7880 livekit/livekit-server --dev
```

然后运行连接真实 LiveKit 的系统测试（未提供该 URL 时该测试会自动跳过）：

```bash
LIVE_PRO_LIVEKIT_TEST_URL=ws://localhost:7880 \
  bin/rspec plugins/discourse-live-pro/spec/system/live_pro_livekit_spec.rb
```

（在开发机上运行请加上 `CI=1`：在 CI 环境之外，Discourse 核心会把每个测试浏览器固定到同一个远程调试端口，这会破坏任何需要启动第二个浏览器会话的系统测试——包括本测试。）

该测试会通过 SFU 驱动一场双浏览器摄像头通话，并复用与 Mesh 测试相同的模拟媒体工具——这也验证了模拟源完全满足 LiveKit SDK 的要求（插件自行采集媒体流并将现成的轨道交给 SDK；SDK 绝不会调用 `getUserMedia`）。

出于同样原因，[本地模拟参与者工具](./local-fake-participants.md)无需任何修改即可直接用于通过 LiveKit 路由的房间。

## LiveKit Agent Builder

Live 支持手动邀请选定的 LiveKit Cloud Agent 加入正在进行的公开 Live 通话。请使用 Agent Builder 在已配置给 Live 的同一个 Cloud 项目中部署该 Agent。该 Agent 无需 `LIVE_AGENT_CREDENTIAL` 或 Discourse HTTP 工具。

### 配置与测试

1. 在 **管理 → 设置** 中启用 `live_pro_livekit_agent_enabled`。系统会自动创建 `live_pro_agent_bot` 账号。Live 会复用现有的 LiveKit URL 和 API 凭据。
2. 通过现有的房间策略让一个公开 Live 房间使用 LiveKit。以真人身份加入该房间，并确认通话确实在使用 LiveKit。Mesh 通话无法邀请 Agent，也不会自动切换传输模式。
3. 以 `live_pro_livekit_agent_invite_allowed_groups` 成员身份（默认为管理员），打开房间的 **…** 菜单（房间页面或侧边栏均可）并选择 **邀请 LiveKit Agent（Invite LiveKit agent）**。通话悬浮窗的 **…** 菜单中也提供相同操作。弹窗会按调度名称（dispatch name）列出已部署到该 LiveKit Cloud 项目的 Agent；选择其中一个发起邀请即可。尚未配置调度名称的 Agent 不会列出，运行在 LiveKit 托管之外的 Worker（例如本地 `pnpm dev` Worker）也绝不会出现在列表中——此时可使用 **改为手动输入名称（Type a name instead）** 手动填写调度名称；当列表为空或不可用时，弹窗会直接显示文本输入框。列表缓存 30 秒；如果在弹窗打开期间刚部署了新 Agent，请点击刷新按钮。请勿填写 `CA_` 开头的部署 ID。
4. 等待 `live_pro_agent_bot` 出现在房间中，然后开口说话。若配置了 Webhook，其在线状态会很快出现；否则请等待下一轮每分钟一次的定时巡检任务。Agent 的开场问候可能会在花名册准入完成之前就开始。
5. 打开机器人的参与者菜单并选择 **踢出（Kick）**。确认其花名册条目和音频随之消失。接着立即从房间菜单再次邀请它。每次邀请都会创建全新会话；不会保存任何封禁时长。
6. 作为最后一名真人用户离开房间，并验证机器人会自动断开连接。再重复一次测试，这次直接强制关闭真人用户的浏览器标签页，等待在线状态过期与对账清理生效。
7. 在机器人处于房间内时关闭该功能开关，验证机器人被移除。重新启用后会复用同一个机器人账号。私密房间、空房间、不在允许邀请组内的用户，以及缺少或未激活机器人账号时，均无法发起邀请。

请将 LiveKit 的 Webhook URL 设置为站点的公开 HTTPS 源地址加上 `/live-pro/livekit/webhook`。即使已配置 Webhook，也请保持定时任务正常运行，以便重试遗漏事件和失败的清理任务。

Agent 始终以发言人身份加入。它们不计入真人人数容量、出勤记录、徽章或参与度统计。房间管理员可以踢出它们；仅 `live_pro_livekit_agent_invite_allowed_groups` 成员（默认为管理员）可以邀请它们。当真人加入房间时，系统绝不会自动调度任何 Agent。

### 托管与服务方行为

LiveKit Agents 框架与调度机制同时支持 Cloud 和自建服务器，但 Agent Builder 与托管 Agent 运行环境属于 Cloud 服务。本界面有意仅支持已配置的 `wss://*.livekit.cloud` 项目。请参阅 [LiveKit Cloud](https://docs.livekit.io/intro/cloud/) 和 [Agent Builder](https://docs.livekit.io/agents/start/builder/)。

邀请被接受仅表示 LiveKit 接受了本次调度，并不代表 Worker 已连接成功。如果机器人未出现，请查看 LiveKit 的会话日志，重点核对调度名称与部署状态。Discourse 仅将机器人与 LiveKit 经鉴权的调度 API 返回的运行中 job 身份绑定；参与者元数据或同名的显示名称均无法授权花名册访问。

LiveKit 控制托管 Agent 的初始连接权限。Discourse 会在允许其进入花名册之前更新这些权限，禁用数据发布并应用房间允许的媒体源限制。请使用受信任的 Agent：在对账完成前，花名册门控无法阻止服务方接入房间。该流程支持音频对话；不会启用 Agent Console 的转录或数据通道功能。

清理记录的生命周期长于已撤销的准入凭证，从而允许对失败的删除操作以及响应不明确的调度创建请求进行对账修复。当机器人从花名册移除时，Discourse 客户端会立即停止播放 Agent 音频。若出现服务端故障，服务方断开连接可能会有所延迟。请参阅 [dispatch API](https://docs.livekit.io/reference/agents/agent-dispatch-service-api/) 与[实现契约](./roadmap/agent-participation.md)。

自动化检查命令：

```bash
LOAD_PLUGINS=1 bin/rspec plugins/discourse-live-pro/spec --exclude-pattern 'plugins/discourse-live-pro/spec/system/**/*_spec.rb'
CI=1 bin/qunit --standalone --target live --filter '/LiveInviteAgentButton|LiveParticipantSidebarContextMenu|live-pro-webrtc-livekit/i'
```

上方的真实 SFU 系统测试覆盖的是真人媒体流。真实的控制台 Agent 对话仍需通过本节的手动步骤检查。

## 手动浏览器检查清单

`livekit-client` 在不同平台上存在仅靠 Chromium 自动化测试无法覆盖的细微差异（例如 Safari 上的 H.264 与 VP8 simulcast 表现、浏览器自动播放策略对插件服务所持有媒体元素的影响、移动端切后台行为）。每当升级内置 SDK 或 LiveKit 服务端版本时，请在 **macOS Safari、iOS Safari 和 Android Chrome** 上针对通过 LiveKit 路由的房间走一遍以下清单：

- [ ] 加入房间；花名册中正常显示自己，且说话状态指示器能准确响应麦克风输入。
- [ ] 无需额外点击即可听到另一位参与者的声音（自动播放恢复机制可能会弹出一次“点击启用音频”提示——这是现有的预期行为）。
- [ ] 开启摄像头；另一位参与者能够看到画面。
- [ ] 接收屏幕共享（当从支持标签页音频的桌面浏览器共享时，应同时听到共享音频）。
- [ ] 静音/取消静音以及按键通话（push-to-talk）操作在对端正常生效。
- [ ] 将应用切到后台（移动端）或让笔记本休眠约 30 秒后再恢复：通话能够自动重连，或在弹出重连提示后重新进入房间。
- [ ] 使用同一账号在第二个标签页/设备上加入同一房间：旧标签页应退出并提示“已在另一个标签页继续”，且花名册人数与状态保持准确。
