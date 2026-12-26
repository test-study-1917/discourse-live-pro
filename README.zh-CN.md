# Live Pro

[English](README.md) | **简体中文**

**Live Pro 变更（2026-11-27）：** 加入房间时默认静音，仅在发言时请求麦克风权限。

Live Pro 是独立的语音和视频房间插件，可以和 Discourse 内置的 Live 同时使用。无需麦克风或浏览器权限即可旁听；需要发言时，点击**取消静音麦克风**（或按下按键通话快捷键）即可。若浏览器拦截了权限请求，你仍可继续收听并在不重新加入房间的情况下再次尝试开启麦克风。在舞台模式下被提升为发言人时，系统会授予发言权限，但不会自动打开麦克风。

实时语音频道会显示在侧边栏中，默认采用点对点（P2P）WebRTC 连接。对于规模更大的通话，站点可以接入托管或自建的 [LiveKit](https://livekit.io) 媒体服务器。

> **上游状态：** 早期 Alpha 阶段 —— 建议先在小范围内测试，再向整个社区开放。

## 功能特性

- **侧边栏优先体验** — 无需切换页面路由，点击房间即可加入或离开，并实时查看带有说话状态指示的参与者头像。
- **静音、拒听与单用户音量调节** — 右键点击任意参与者（或使用三点菜单）即可进行音频控制；房间管理员可以踢出参与者。
- **语音设置与麦克风测试** — 提供输入/输出设备选择器、实时输入电平表，以及可在音量低于设定阈值时停止传输的输入灵敏度门限。偏好设置会按设备保存在 `localStorage` 中。
- **用户自建房间** — 所属用户组拥有权限的用户会在侧边栏看到「+」按钮，可直接创建房间；房间创建者和管理员可以在应用内编辑房间。
- **直接呼叫** — 拥有权限的用户可以从他人的用户卡片或个人主页发起语音呼叫。
- **主题化提示音** — 呼叫、连接/断开、用户加入/离开以及静音/拒听切换等合成提示音，会跟随每位收听者现有的**聊天通知（Chat notifications）**音效设置；若设置为**无（None）**、缺失或为旧版选项，则回退使用**经典简洁（Classic and clean）**。
- **降噪** — 可选基于 WebAssembly 的 DTLN 等背景噪声过滤引擎。参见[降噪](#降噪)。
- **实时字幕** — 可选的收听端实时字幕，由基于 WebGPU 在本地运行的 Cohere 或 Parakeet 语音识别驱动。参见[实时字幕](#实时字幕)。
- **舞台模式** — 音频舞台房间，版主和发言人位于舞台上，最多支持 200 名听众加入观众席。听众可以举手排队申请上台；版主可以批准申请（仅限本次会话的发言人）、邀请听众发言、暂停申请、拒绝并设置冷却时间，或对所有听众静音指定发言人；发言人也可随时退回观众席。参见[舞台房间](docs/stage-rooms.md)。
- **视频与屏幕共享** — 默认允许登录用户使用。每个房间在 `/live-pro/r/<slug>` 都有独立完整页面并展示网格画面；开关摄像头或屏幕共享无需重新协商，且发送端仅向实际停留在视频页面的对端编码传输。各个房间可单独关闭此功能。参见[视频](#视频)。
- **带背景模糊的视频设置** — 每个房间的视频设置弹窗都包含实时预览、摄像头设备选择，以及基于 MediaPipe 的背景模糊和可调节强度滑块。参见[背景模糊](#背景模糊)。
- **点对点文件传输** — 可选的 Mesh 房间内文件传输，默认单文件上限可配置（默认 100 MiB），提供显式接收确认、进度/取消控制以及仅另存为附件保存。默认禁用；文件不会上传到 Discourse 服务器，也不会进行病毒扫描。参见[文件传输](docs/file-transfers.md)。
- **纯浏览器 WebRTC** — 通过 Discourse + MessageBus 进行信令交换；媒体流保持点对点传输，无需部署 SFU/MCU。
- **可选 LiveKit SFU** — 将插件指向自建 LiveKit 服务器后，可将所有房间（或按房间单独启用的房间）路由至该服务器，以支持企业级大规模通话；其余功能保持完全一致。参见 [LiveKit](#livekit-sfu-媒体服务器)。

## 安装

将本仓库克隆到 `plugins/discourse-live-pro`，保留 Discourse 原有的 `plugins/live`。重新构建后，在 **管理 → 插件 → Live Pro → 设置** 中开启 `live_pro_enabled`。两款插件可分别启停，房间、设置和历史记录各自保存。

`app.yml` 安装示例、兼容的 Discourse 版本与回滚方法见[安装指南](docs/live-pro-maintenance.md)。

## 配置

| 设置项 | 说明 |
| --- | --- |
| `live_pro_file_transfer_max_size_mb` | 单文件大小上限，单位为二进制 MiB（1 MiB = 1,048,576 字节）。默认 `100`；整数范围 `1–102400`（100 GiB）。接收磁盘配额为当前上限的两倍（包含等待删除的文件）；浏览器存储配额限制仍然适用。流式窗口大小仍为 8 MiB。 |
| `live_pro_file_transfer_allowed_groups` | 允许在 Mesh 房间内发送文件的用户组（默认为空，表示禁用所有文件传输）。参见[文件传输](docs/file-transfers.md)。 |
| `live_pro_enabled` | 总开关。 |
| `live_pro_allowed_groups` | 允许访问实时房间的用户组（默认：所有人）。 |
| `live_pro_create_room_allowed_groups` | 允许创建新房间的用户组（默认：管理员、版主、TL2 信任等级 2 级用户）。 |
| `live_pro_direct_calls_allowed_groups` | 允许发起直接呼叫的用户组。默认留空，即关闭。 |
| `live_pro_max_rooms_per_user` | 每位创建者可拥有的最大房间数（默认 `5`）。 |
| `live_pro_participant_ttl_seconds` | Redis 在线状态 TTL，单位为秒（默认 `30`）。客户端心跳每 10 秒刷新一次。 |
| `live_pro_video_allowed_groups` | 允许共享摄像头的用户组（默认：登录用户）。留空将在全站关闭摄像头功能。 |
| `live_pro_screen_share_allowed_groups` | 允许共享屏幕的用户组（默认：登录用户）。留空将在全站关闭屏幕共享功能。 |
| `live_pro_local_recording_allowed_groups` | 允许在本机录制通话的用户组。默认留空，即关闭。 |
| `live_pro_video_max_publishers` | 每个房间同时发布视频/屏幕共享的最大人数（默认 `8`）。 |
| `live_pro_video_background_blur_enabled` | 是否允许用户模糊其摄像头背景（默认开启；需先开启视频功能）。 |
| `live_pro_subtitles_enabled` | 允许成员在本机开启实时字幕（默认关闭，需要 WebGPU）。 |
| `live_pro_stt_model_base_url` | 自建字幕模型镜像地址。留空时从 Hugging Face 下载。 |
| `live_pro_stun_servers` | STUN 服务器地址（使用竖线 `\|` 分隔）。 |
| `live_pro_turn_servers` | 用于 NAT 穿透的 TURN 服务器地址。 |
| `live_pro_livekit_url` | 自建 LiveKit 服务器的 WebSocket URL（留空表示仅使用 P2P Mesh）。 |
| `live_pro_livekit_api_key` / `_api_secret` | 用于签发短期房间令牌的 LiveKit API 凭据。 |
| `live_pro_livekit_room_policy` | 指定哪些房间使用 LiveKit：`disabled`（默认）、`per_room` 或 `all_rooms`。 |

## 视频

观看投屏时，画面左上角有两个独立按钮。普通房间和舞台房间都可以直接缩放，舞台发言人也可以调整自己的投屏预览。

- **显示器**：只看这一路投屏，收起其他画面、听众席和侧边栏。有房间聊天时，消息显示在右侧或下方。点击同一位置的**网格**图标恢复布局。
- **放大镜**：点开后用 **− / +** 在 100%–400% 之间缩放。放大后用鼠标或手指拖动，点击弯箭头重置。点击画面收起面板。

切换布局会保留各路投屏的缩放比例和查看位置。共享结束后恢复原布局。所有调整只影响自己的视图。

当用户所属用户组被允许开启摄像头或屏幕共享（且房间自身的视频开关处于开启状态）时，`/live-pro/r/<slug>` 房间页面会在常规控制栏旁显示视频网格视图。音频加入依然保持侧边栏优先且行为不变；视频内容仅呈现在房间页面中。

- 依然为纯 Mesh 架构：每个对等连接上都会预先协商好一个视频 m-line，因此开启/关闭摄像头或屏幕共享只需通过 `replaceTrack` 即可完成，无需重新协商。
- 发送端只会向当前正停留在房间页面上的参与者（带有 `watching_video` 在线状态标记）附加视频流 —— 每跳过一个未观看的对端即可节省一整路编码器会话。
- 编码清晰度会随观看人数动态下调（≤3 名观看者为 720p，≤6 名为 480p，更多观看者为 360p），并受 `live_pro_video_max_publishers` 上限约束。
- 每位用户的摄像头与屏幕共享互斥。在启用了视频的舞台房间中，版主和发言人可以发布摄像头和屏幕共享；听众保持只收听/只观看状态。
- 在通过 LiveKit 路由的房间中，上述 Mesh 传输细节将改由 SFU 处理：每路轨道仅发布一次并启用 simulcast（多分辨率流），按观看者门控的逻辑在订阅端执行。界面交互、`watching_video` 标记以及发布者数量上限的行为完全一致。

完整设计请参阅 [docs/roadmap/video-screenshare.md](docs/roadmap/video-screenshare.md)。

### 屏幕共享故障排查

屏幕共享比摄像头依赖更多系统环境条件，且失败时浏览器控制台通常只抛出通用的 `NotAllowedError`：

- **Wayland 下的 Linux**：屏幕采集通过 `xdg-desktop-portal` + PipeWire 完成。如果选择器窗口从未弹出且立刻报错，请检查 `systemctl --user is-active graphical-session.target xdg-desktop-portal` —— 若合成器会话未接入 systemd（常见于极简窗口管理器配置），portal 将无法启动。摄像头本身不受此影响，因此很容易被误判为应用 Bug。
- **macOS 版 Firefox**：需要在系统设置中授予“屏幕录制”权限，且必须完全重启浏览器后才会生效。
- **非安全开发源（Insecure dev origins）**：`getDisplayMedia` 强制要求安全上下文（Secure Context）。Firefox 中用于在普通 HTTP 开发域名下放行 `getUserMedia` 的 `about:config` 覆盖项**不会**延伸适用于屏幕采集 —— 请使用 `https://` 或 `localhost` 源地址。

## 背景模糊

摄像头发布者可以在房间页面的视频设置弹窗（齿轮菜单）中开启背景模糊。人像分割完全在发布者本地设备上运行，采用编译为 WebAssembly 的 [MediaPipe](https://github.com/google-ai-edge/mediapipe) 自拍分割模型（Apache-2.0 协议）—— 未经处理的视频流不会离开浏览器，观看端也无需承担任何额外计算开销。

```
Camera → hidden <video> → MediaPipe ImageSegmenter (person mask)
       → canvas composite (blurred frame + sharp person cutout)
       → canvas.captureStream() → WebRTC peers
```

模糊强度滑块可实时调整合成效果；开关切换会通过 `replaceTrack` 在所有对端之间无缝替换视频轨，无需重新协商。偏好设置会按设备保存在 `localStorage` 中。

MediaPipe 运行时、Wasm 二进制文件及 `selfie_segmenter.tflite` 模型（均采用 Apache-2.0 协议，© Google）打包内置于 [discourse_voice_assets](https://github.com/discourse/discourse_voice_assets) gem 中（在此由 `public/javascripts/<gem version>/mediapipe/` 路径提供服务）。其中的 `scripts/fetch-mediapipe-assets.sh` 脚本固定了 `@mediapipe/tasks-vision` npm 包版本与模型版本，并会校验模型的 SHA-256 校验和。

## LiveKit SFU 媒体服务器

默认情况下媒体传输采用纯点对点（P2P）模式，这非常适合小型房间，但上行带宽开销会随房间人数线性增长。部署你自己的 [LiveKit](https://livekit.io) 服务器并配置 `live_pro_livekit_url`、`live_pro_livekit_api_key`、`live_pro_livekit_api_secret` 和 `live_pro_livekit_room_policy` 后，即可将房间路由至 SFU —— 无论房间规模多大，每位参与者对每路轨道都只需发布一次。

- 服务器会在首位参与者加入通话时选定该次通话的传输模式，并在整个通话期间锁定该模式；同一个房间绝不会跨两种传输模式分裂，配置修改仅在下一次新建通话时生效。
- 在线状态、会话、统计数据、静音/拒听/按键通话（PTT）、降噪以及背景模糊均与传输层无关 —— 在两条路径下表现完全一致。
- 固定版本的 `livekit-client` SDK 内置在 `discourse_voice_assets` gem 中（由 `public/javascripts/<gem version>/livekit/` 提供服务；可通过该 gem 的 `scripts/build-livekit-bundle.sh` 重新构建），并且仅在使用 LiveKit 路由的房间中才会在浏览器加载 —— 纯 Mesh 部署不会下发任何 LiveKit 字节。

完整的部署手册（资源配置、防火墙/CSP 说明、验证方法、应急开关）以及手动浏览器检查清单，请参阅 [docs/livekit.md](docs/livekit.md)。

## 降噪

支持在浏览器中以 WebAssembly AudioWorklet 形式运行多种可选的 AI 降噪引擎。用户可在语音设置弹窗或麦克风按钮的下拉菜单中选择模式（关闭 / 标准 / 某款 AI 引擎）；当确认 AI 引擎处于激活状态时，麦克风按钮上会显示徽标提示。偏好设置按设备保存在 `localStorage` 中。在 AI 模式下，浏览器原生的 `noiseSuppression` 约束会被关闭，避免滤波器重复叠加。

| 引擎 | 来源 | 资源体积 | 特点 |
| --- | --- | --- | --- |
| RNNoise | [xiph/rnnoise](https://github.com/xiph/rnnoise) @ v0.1.1（经典模型） | ~130KB wasm | 轻量级，CPU 占用最低 |
| DTLN | [dtln-rs](https://github.com/DataDog/dtln-rs) | ~6MB wasm | 均衡 |
| DeepFilterNet3 | [DeepFilterNet](https://github.com/Rikorose/DeepFilterNet)（基于 tract） | ~9.5MB wasm + 8MB 模型 | 音质最佳，CPU 占用最高 |

```
Microphone → AudioContext → AudioWorkletNode (engine) → MediaStreamDestination → WebRTC peers
```

所有引擎共用同一个 Worklet 运行时（位于 `discourse_voice_assets` gem 中的 `src/ns-worklet/runtime.js`）与通信协议：主线程拉取引擎资源并将字节数据发送给 Worklet，Worklet 完成实例化并在一次预热降噪成功后回复 `ready` 握手信号 —— 只有在收到该信号后，经过降噪处理的音轨才会被发布，从而确保一旦启用即表示滤波器已真正就绪运行。

预构建的资源随 [discourse_voice_assets](https://github.com/discourse/discourse_voice_assets) gem 以固定文件名发布，并通过带有 gem 版本号的路径（`public/javascripts/<gem version>/<engine>/`）对外提供服务，客户端从站点序列化器获取该路径 —— 带版本号的 URL 能够使不可变的 `/plugins/` 缓存失效，因此升级 gem 版本无需修改插件代码。该 gem 的构建脚本会从固定 commit 克隆各上游仓库（并在需要时应用补丁）；`spec/integrity/live_pro_assets_spec.rb` 会核对加载器引用的文件名与 gem 的 vendor 目录树是否一致。

## 实时字幕

在通话栏点击字幕按钮开关字幕。点击旁边的箭头可选择字幕模型或开始转写。

启用字幕后，浏览器用 WebGPU 在本地转录收到的远端语音，不会将音频传给转写服务。站点通过 `live_pro_subtitles_enabled` 开启该功能，Mesh 和 LiveKit 均可使用。

每路麦克风流由 Silero VAD 检测发言边界，统一交给 Web Worker 转录。持续发言时，临时字幕约每 1.5 秒更新一次，发言结束后显示最终文本。

在语音设置中选择模型，浏览器会记住选择。**中文通话请选 Cohere Transcribe 2 Nano**（默认，约 280 MB）或 Cohere Transcribe 2（约 1.3 GB），两者都支持 14 种语言。Parakeet Ultra（约 410 MB）与 Redux（约 210 MB）支持 25 种欧洲语言。切换模型后，浏览器仅保留当前模型。

运行时资源包（Worker、VAD、onnxruntime，约 30 MB）固定版本并打包在 `discourse_voice_assets` gem 中（由 `public/javascripts/<gem version>/stt/` 提供服务，通过 gem 的 `scripts/build-stt-assets.sh` 构建）。模型权重**不会**随代码库提交：它们会在首次使用时从 Discourse 的 HuggingFace 仓库（[Discourse/Discourse-STT](https://huggingface.co/Discourse/Discourse-STT)，已锁定特定 commit；保存在持久化的 Cache API 存储中）下载，或者从通过 `live_pro_stt_model_base_url` 配置的自建镜像站下载 —— 需要镜像的文件清单及配置方式请参阅 [docs/subtitles-model-mirror.md](docs/subtitles-model-mirror.md)。

gem 中还随构建脚本附带了端到端冒烟测试脚本（`scripts/smoke-stt-worker.mjs`，可在 Chromium 中基于 WebGPU 运行真实模型）。

## 开发

```bash
bin/rspec plugins/discourse-live-pro/spec          # Ruby 测试
```

核心入口文件：

- `app/controllers/live_pro/rooms_controller.rb` — 房间 CRUD、信令转发、参与者状态管理（静音/拒听/视频/观看状态）
- `app/controllers/live_pro/page_controller.rb` — 提供 `/live-pro/r/:slug` 独立完整房间页面
- `lib/live_pro/guardian_extension.rb` — 权限控制（基于用户组的访问与房间创建权限）
- `assets/javascripts/discourse/app/services/live-pro-webrtc.js` — WebRTC 编排、音频控制、视频/屏幕共享发布、提示音效
- `assets/javascripts/discourse/initializers/live-pro-sidebar.js` — 侧边栏区块、点击与右键菜单处理
- `assets/javascripts/discourse/components/live-pro/room-page.gjs` — 房间页面：视频网格、通话控制、观看生命周期管理

## 已知限制

- 默认的点对点（P2P）拓扑意味着大型房间可能会触及浏览器连接数/带宽上限；超出承载能力的房间需要配合 [LiveKit 服务器](docs/livekit.md) 使用。
