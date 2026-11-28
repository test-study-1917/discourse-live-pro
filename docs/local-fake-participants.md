# Live Pro 本地模拟参与者工具

这是一个仅供开发者使用的测试工具，可启动多个 Playwright 浏览器上下文，将每个上下文分别登录为机器人用户，注入模拟的摄像头/音频/屏幕共享媒体流，并加入一个 Live Pro 房间。它专为本地交互式 WebRTC 测试而设计，而非用于 CI。

## 快速开始

在 Discourse 源码目录内的本插件目录下运行：

```bash
pnpm install
DISCOURSE_URL=http://localhost:4200 ROOM=watercooler BOT_COUNT=3 \
  pnpm live-pro:bots -- --headed --screenshots
```

默认情况下，该工具使用 Discourse 仅限开发/测试环境的 `/session/:username/become.json` 登录路由。这意味着指定的用户名必须已提前存在，且目标站点必须允许访问该路由。

## 机器人配置

如果存在 `.local/live-pro-bots.json` 文件，工具会优先使用该配置，而不再自动生成 `live_pro_bot_N` 用户名。

可从示例文件创建：

```bash
mkdir -p .local
cp docs/examples/live-pro-bots.example.json .local/live-pro-bots.json
```

示例：

```json
[
  {
    "username": "live_pro_bot_1",
    "label": "Alice fake camera",
    "color": "#2563eb",
    "accent": "#f97316"
  },
  {
    "username": "live_pro_bot_2",
    "label": "Bob fake camera",
    "color": "#16a34a",
    "accent": "#7c3aed"
  }
]
```

也可以直接通过环境变量传入 JSON：

```bash
LIVE_BOTS_JSON='[{"username":"alice"},{"username":"bob"}]' \
  DISCOURSE_URL=http://localhost:4200 ROOM=watercooler pnpm live-pro:bots -- --headed
```

## 常用参数

```bash
pnpm live-pro:bots -- --help
```

常用标志位：

- `--headed`：显示浏览器窗口。
- `--screenshots`：将截图输出到 `tmp/live-pro-bots/`。
- `--trace`：将 Playwright trace 压缩包输出到 `tmp/live-pro-bots/`。
- `--record-video`：将 Playwright 录屏视频输出到 `tmp/live-pro-bots/`。
- `--screen-share-bot 1`：让第 1 个机器人开启模拟屏幕共享。
- `--hold-ms 30000`：30 秒后自动关闭；若不指定则会一直运行直到按下 Ctrl-C。
- `--no-camera`：加入房间时不立即开启摄像头。

## 密码登录模式

针对非开发环境站点，可使用密码登录模式，并将凭据存放在已被 git 忽略的本地文件中：

```json
[
  { "username": "live_pro_bot_1", "password": "local-only-password" },
  { "username": "live_pro_bot_2", "password": "local-only-password" }
]
```

然后运行：

```bash
LOGIN_MODE=password DISCOURSE_URL=https://example.test ROOM=watercooler \
  pnpm live-pro:bots -- --headed
```

切勿将真实密码或凭据提交到代码仓库。

## 说明

- 该工具在通过 LiveKit 服务器路由的房间中无需任何修改即可正常工作：插件本身负责获取媒体流（通过同样的模拟源）并将已就绪的轨道交给 SDK，因此 `livekit-client` 不会调用 `getUserMedia`。
- 每个机器人使用独立的基于 canvas 的摄像头视频流，画面上带有清晰标签和动态帧标记。
- 音频流来自极低增益的振荡器，这样浏览器能够识别到真实的音轨，同时不会产生可听见的噪音。
- `getDisplayMedia` 会返回一个单独的模拟屏幕共享 canvas，画面派生自对应机器人的信号源。
- 浏览器控制台日志会以机器人用户名为前缀回显到终端。
