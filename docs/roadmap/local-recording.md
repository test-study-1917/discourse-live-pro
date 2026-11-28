# 本地（浏览器内）录制

## 概述

目前仅 LiveKit 通话支持服务端录制（由 `Live::RecordingManager` 驱动 LiveKit Egress）。Mesh 通话的媒体路径上没有服务器节点，因此无从在服务端录制。本方案新增**本地录制**功能：参与者使用 `MediaRecorder` 在自己的浏览器中录制通话，录制文件绝不会离开其本地设备。

这一设计本身并不局限于 Mesh 模式。对于未配置 Egress 的站点上的 LiveKit 通话，或无权启动服务端录制的用户，同样可以使用它——因此它作为一个独立的“本地录制”控件提供，而不只是一套针对 Mesh 的权宜之计。

服务端唯一参与的部分是**可见性**：发起本地录制时，会在全房间范围内亮起与 LiveKit 录制相同的“正在录制”指示器（`LiveRecordingBadge`）。

## 为什么不直接捕获当前标签页及其音频

`getDisplayMedia({ audio: true, preferCurrentTab: true })` 看起来只需一行代码，但标签页音频并不是正确的音频来源：

- **缺失录制者自己的麦克风。** 浏览器标签页绝不会将本地用户的声音回放给自己，因此录出来的音频会包含除了录制者以外的所有人。
- **浏览器兼容性限制。** 仅 Chromium 支持采集标签页音频。Firefox 的 `getDisplayMedia` 不支持采集音频；Safari 既无法采集单个标签页，也无法采集其音频。移动端浏览器则完全没有 `getDisplayMedia`。
- **本地输出设置会渗入录制。** 单用户音量调节、拒听状态以及输出设备切换都会改变标签页实际播放出来的声音。

因此本设计将音视频拆开处理：**音频由我们自行混音，视频来自屏幕/标签页采集。**

## 设计方案

### 音频：Web Audio 混音

所有音频输入源在客户端均已现成可用：

- 远端麦克风流 —— `RemoteStreamRegistry#allStreams()`
- 远端屏幕共享音频 —— `RemoteStreamRegistry#allScreenAudioStreams()`
- 本地麦克风流（经过降噪和输入门限 / 按键通话处理之后，确保录制的声音与其他参与者实际听到的声音一致）

每一路音频分别通过一个 `MediaStreamAudioSourceNode` 接入同一个共享的 `createMediaStreamDestination()`（与 `noise-suppression.js` 和 `input-gate.js` 采用相同模式）。随着对端加入、离开或开始共享，注册表的 `onChange` 回调会动态添加或移除音频源。两种传输方式都会写入该注册表，因此混音器与传输方式无关。

该方案在所有浏览器上均可运行，且无需额外的权限弹窗。

### 视频：显示采集（可选）

```js
navigator.mediaDevices.getDisplayMedia({
  video: true,
  audio: false,
  preferCurrentTab: true,
  selfBrowserSurface: "include",
  surfaceSwitching: "exclude",
});
```

- 在 Chromium 中，`preferCurrentTab` 会将弹窗简化为单个“共享此标签页”的确认框。
- 在 Firefox 和 Safari 中，用户则需要选择要共享的窗口或屏幕。
- 如果显示采集不可用或被用户拒绝，则回退为仅录制纯音频。

已否决方案：将视频宫格合成绘制到 `<canvas>` 上再调用 `captureStream()`。原因是当用户切换到其他标签页时，浏览器会节流隐藏标签页中的 `requestAnimationFrame`，导致视频画面立即卡住。显示采集不存在这个问题。

### 录制与存储

- 将显示采集的视频轨（如有）与混音后的音频轨合并放入同一个 `MediaStream`，交由 `MediaRecorder` 录制。
- 通过 `MediaRecorder.isTypeSupported` 选择容器格式：支持时优先使用 `video/mp4;codecs=avc1,opus`（新版 Chromium、Safari），否则使用 `video/webm;codecs=vp9,opus`；纯音频录制则使用 `audio/mp4` 或 `audio/webm;codecs=opus`。
- 切勿将分片缓存在内存中（一小时 720p 视频可达数百 MB）。通过 `start(timeslice)` 将每秒分片流式写入源私有文件系统（OPFS）中的文件；当 OPFS 写入不可用时再回退到内存缓冲。停止录制时触发文件下载。
  已否决 `showSaveFilePicker()`：它需要单独的用户手势触发，而用户手势已经在显示采集确认弹窗时被消耗掉了。
- `MediaRecorder` 输出的 WebM 缺乏总时长与索引关键帧（cues），导致播放器无法拖动进度条。优先选用 MP4；若确实需要修复 WebM，则必须将相关依赖放在 Discourse 核心中并通过 `load-*.js` 封装加载（插件不能直接导入 npm 模块）。

### 生命周期

以下情况会停止并完成录制封装：

- 再次点击录制按钮
- 显示采集视频轨触发 `ended` 事件（例如点击了浏览器自带的“停止共享”浮条）
- 离开通话或切换房间

录制进行期间，通过 `beforeunload` 守卫在刷新页面前发出警告，因为尚未刷入的内容会丢失。

菜单入口使用 `{{on "click"}}` 绑定处理函数，而不是 `DButton` 的 `@action`：Firefox 仅允许在 click 事件分发同步周期内调用 `getDisplayMedia`，而 `@action` 会通过 `next()` 延迟调度。

## 控制入口

在房间页面和通话悬浮窗的更多（三点）菜单中提供统一的一项“录制到此设备”，不拆分成独立的“仅音频”和“含视频”两个入口。现有的录制指示徽标已经能让正在进行的录制一目了然，因此主通话控制栏无需专门占用按钮位置。

1. 不支持 `getDisplayMedia` 的浏览器（移动端）会直接开始纯音频录制。
2. 其余浏览器在点击后打开标签页采集提示框。若用户拒绝或采集失败，则弹窗询问是否改为仅录制音频。
3. 再次点击该菜单项即可停止录制并下载文件（通过 `deliverBlobDownload` 触发，因此移动端 App 桥接也能正常下载）。

当用户当前有权限发起服务端（LiveKit）录制时，该菜单项会被隐藏，避免界面上出现两种录制入口造成困惑。

## 复用录制指示器

`LiveRecordingBadge` 已经渲染在所有展示通话的位置（房间页眉、通话悬浮窗）。现在只要出现以下任一情况，它就会显示：服务端录制（`room.recording`）、当前用户自己的本地录制，或花名册中任意带有 `is_recording_locally` 的参与者。悬停提示（tooltip）会逐行列出每个正在录制的来源。

该标记沿用实时转录 `is_transcribing` 的先例，而不单独新增 Redis 键：

- `POST /live/rooms/:id/state` 接收 `recording_locally` 参数。开启该状态需要通过 `can_record_live_locally?` 权限校验；关闭则始终允许。
- 它存储在参与者元数据中，因此离开、踢出、重连和在线状态过期都会自动清除该标记，无需额外清理逻辑，且现有的参与者广播消息也会顺带携带它。
- 在你加入房间之后才开始本地录制的参与者，会像服务端录制一样弹出 Toast 通知播报；加入时已经在录制中的参与者仅通过徽标展示。
- 服务端录制与本地录制互不阻塞。

该指示器基于诚信原则（good-faith）：技术上无法阻止任何人使用操作系统自带的录屏软件，但本功能让内置录制行为保持透明可见。

## 设置项

- `live_local_recording_allowed_groups`：默认为空，即关闭该功能。向客户端暴露为 `current_user.live_can_record_locally`。

## 尚未实现的部分

- 使用 Element Capture（`RestrictionTarget`）或 Region Capture（`CropTarget`）将采集区域裁剪到通话区域。这要求目标元素始终保持渲染，而通话悬浮窗会随用户跨页面移动，将其限定到悬浮窗会导致页面跳转时画面冻结。需先针对悬浮窗场景设计方案。
- 从崩溃标签页遗留的存储中恢复未完成录制。超过一小时的残留文件会在下一次开始录制时被删除。

## 测试

- RSpec：`recording_locally` 状态标记（允许、拒绝、始终可清除）以及 `can_record_live_locally?`。
- QUnit：容器格式与文件名选择、新录制者播报、录制按钮的纯音频/标签页采集/回退路径，以及徽标提示文案。
- 自动化无法覆盖的部分：真实的屏幕采集与录制过程（无头浏览器无法执行）。需在 Chromium、Firefox 和 Safari 中手动验证。
