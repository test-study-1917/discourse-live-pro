# Live Pro 架构

Live Pro 为 Discourse 增加了轻量级 WebRTC 实时房间功能，无需通过服务器代理音视频流。媒体数据可通过两种传输方式之一运行——默认的点对点（P2P）Mesh 模式，或可选的自建 [LiveKit](https://livekit.io) SFU 模式（参见 [livekit.md](./livekit.md)）——而其余所有部分（在线状态、会话、成员花名册、房间管理）均与传输方式无关。整体由以下各层组成：

## 后端

- **模型（Models）**
  - `LivePro::Room`：描述每个实时空间，保存所有者、slug、可见性和容量等元数据。创建者会自动晋升为房间版主。带有 `ephemeral` 标记的房间是由其他功能通过程序创建的临时房间，不会出现在任何房间发现界面中（参见 [ephemeral-rooms.md](./ephemeral-rooms.md)）。
  - `LivePro::RoomMembership`：将用户关联到房间，并存储参与者/版主等角色信息。
- **服务（Services）**
  - `LivePro::ParticipantTracker`：在 Redis 中以较短的 TTL 存储每个房间当前已连接用户的列表。加入/离开操作会刷新 MessageBus 订阅者。同时会在 Redis 中锁定每次实时通话的传输模式（`mesh` 或 `livekit`），确保同一场通话的所有参与者使用相同传输方式；当房间清空时解除锁定。
  - `LivePro::RoomBroadcaster`：向 `/live-pro/rooms/:id` MessageBus 频道发送参与者快照，使 Ember 客户端能够实时更新侧边栏。
  - `LivePro::DirectoryBroadcaster`：通过向 `/live-pro/rooms/index` 广播房间 CRUD 事件，保持各客户端侧边栏列表同步。会跳过临时房间，临时房间绝不会出现在房间目录中。
  - `LivePro::EphemeralRoomManager`：创建临时房间的唯一入口，并负责基于 TTL 的过期清理（由定时任务驱动）。接口约定见 [ephemeral-rooms.md](./ephemeral-rooms.md)。
  - `LivePro::SignalRelay`：通过 MessageBus 在对等端之间转发原始 WebRTC SDP/ICE 负载，而不触及媒体数据（仅限 Mesh 房间）。客户端按加入响应中的游标订阅 `/live-pro/rooms/:id/signal`。该频道在最后一条信令发出两分钟后清空积压，不影响参与者频道。
  - `LivePro::Livekit`：签发短期、最小权限的 LiveKit 访问令牌（HS256 JWT），并根据 `live_pro_livekit_room_policy` 判断房间是否符合使用 SFU 的条件。`LivePro::Livekit::RoomServiceClient` 通过 Twirp-JSON 尽力将踢人、角色变更和删除房间等操作同步至 LiveKit 服务器。
- **控制器（Controllers）**
  - `RoomsController` 提供房间 CRUD、加入/离开、参与者状态及信令接口。
  - `RoomMembershipsController` 允许版主显式管理房间成员资格。
- **权限控制（Authorization）**
  - Guardian 扩展负责校验房间可见性、成员资格与管理权限。站点设置定义了哪些用户组可以创建/管理房间，并限制每位用户可拥有的房间数量上限。
  - 摄像头和屏幕共享是独立的用户组门控能力，会根据房间自身的媒体开关及用户的发言权限分别解析。发布权限会在状态接口中进行强制校验，在 LiveKit 房间中还会通过令牌的 track-source 授权进行限制。每个房间的序列化数据会携带当前查看者自身的两项权限以供前端界面使用，而花名册中的每条记录也会携带对应发送者的服务端签发权限——因为 Mesh 对等端直接交换媒体流，接收端必须依据服务端认证的发送者权限及其发布状态来对视频与屏幕音频做门控。

## 前端

- **服务（Services）**
  - `live-pro-rooms`：拉取初始房间数据、订阅 MessageBus 频道、更新受追踪的侧边栏状态，并将参与者事件转发给界面。
  - `live-pro-webrtc`：管理 `navigator.mediaDevices` 采集，在 Mesh 房间中为每个对端维护一个 `RTCPeerConnection`，或在 LiveKit 房间中为每个房间维护一个 `LivekitRoomSession`；在 Mesh 房间中通过 `signal` 接口交换 offer/answer/candidate，并保持远端音频元素同步。两种传输方式共享同一套远端媒体注册表，因此下游所有组件都与传输方式无关；打包内置的 `livekit-client` 仅在加入 LiveKit 房间时动态导入。
- **侧边栏集成**
  - `live-pro-sidebar` 初始化器注册一个侧边栏区块，为每个房间生成自定义链接。每个链接会将其标签替换为内联头像缩略图（及人数计数），从而在不修改核心侧边栏组件的情况下直观展示当前在线参与者。
- **房间界面**
  - `live-pro-room` 路由/控制器拉取完整房间元数据、渲染参与者列表，并驱动 WebRTC 服务加入或离开房间。`voice-canvas.gjs` 在通话激活期间仅为远端语音及活跃的屏幕共享音频挂载 `<audio>` 播放节点。
  - 演示布局会自动聚焦展示首个屏幕共享或开启中的摄像头画面。观看者可在参与者的视频宫格菜单中在本地覆盖这一选择；通过标准控制栏切换布局则会恢复自动选择逻辑。

## 消息流转

1. 用户加入房间 → `POST /live-pro/rooms/:id/join` 解析本次通话的传输模式（并在本次通话生命周期内锁定在 Redis 中），将用户加入 Redis，然后广播参与者列表。对于 LiveKit 通话，响应还会附带服务器 URL 和短期访问令牌。
2. 客户端每 10 秒通过 `POST /live-pro/rooms/:id/heartbeat` 刷新一次在线状态（TTL 为 30 秒），此过程不会重复广播参与者列表。
3. 在 Mesh 通话中，收到广播的参与者会建立 `RTCPeerConnection` 对象（仅用户 ID 较小的一方发送 offer 以避免信令冲突 glare），并通过 `POST /live-pro/rooms/:id/signal` 转发 SDP/ICE 负载。在 LiveKit 通话中，客户端则改为与 SFU 建立单一连接并在其中发布/订阅流；`signal` 接口会拒绝来自此类房间的负载。
4. 音频直接在对等端之间传输（或经由站点自建的 LiveKit 服务器转发）；Discourse 仅传输 JSON 信令事件。
5. 侧边栏和房间页通过 MessageBus 更新成员名单。两种传输模式都以 Redis 在线状态为准。Mesh 通话中，成员心跳过期后仍可能收到媒体流，因此只要会话还能恢复，名单就会保留该成员并标注“正在重连”。客户端保留已有连接，不主动向重连中的成员新建连接。

## 房间聊天

房间可以关联到已开启线程（threading）功能的现有 Chat 频道。打开房间聊天面板时会关联该频道并加载当前会话，不会预先创建消息或线程。空面板使用 Chat 的待建线程编辑器（pending-thread composer），关联真实频道和本地消息草稿。它具备常规的编辑器和文件上传器，但在持久化线程创建之前不会建立线程输入状态（typing）订阅。

首次发送时，文本和上传 ID 会提交到 `POST /live-pro/rooms/:id/chat_message`。`LivePro::ChatSession` 通过房间锁串行化首次发送请求，创建一条带房间标签（hashtag）的起始消息并开启线程，或者直接回复到其他参与者刚刚创建好的线程中。支持仅含附件的消息。响应会返回已接收的消息 ID；如果后续加载线程失败，客户端会重试加载而不是重复提交该消息。若起始消息已发布但线程创建失败，Chat 的删除服务会撤回该消息并修复频道追踪状态。

会话更新通知不包含消息正文或频道标识符。客户端通过带权限校验的会话接口获取状态。在首次发送或文件上传进行期间，面板会暂缓切换到 Chat 的常规线程界面，待完成后再迁移未发送的文本和已完成的上传附件。面板还会将待发送的房间草稿与已有的线程草稿合并。

`live-pro-chat-drafts` 按用户、房间和关联频道在内存中保留待发送草稿，使面板在关闭并重新打开后不会丢失草稿。待发送草稿不会在整页刷新后保留，也不会跨设备同步。已持久化线程的草稿使用 Chat 常规的草稿管理器。未发送过消息的房间会话不会产生空线程或自动消息；被放弃的上传文件则沿用现有的上传清理机制。
