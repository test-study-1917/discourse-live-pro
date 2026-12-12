# 安装与维护 Live Pro

将 Live Pro 安装为 `plugins/discourse-live-pro`，并与 Discourse 内置的 `plugins/live` 并存。本发行版适配 Discourse 提交 `0ff6b3bb682d213489813c50d72b72f587d343aa`，包含其前端 API 与 `discourse_voice_assets` 0.3.0。Live Pro 是[该提交下内置插件](https://github.com/discourse/discourse/tree/0ff6b3bb682d213489813c50d72b72f587d343aa/plugins/live)的分支版本，并保留其[许可证](../LICENSE.txt)与[版权声明](../COPYRIGHT.md)。

## Docker 安装

在 `containers/app.yml` 中固定宿主 Discourse 版本，并在现有的 `hooks.after_code` 条目下添加克隆步骤。请将 `LIVE_PRO_REVISION` 替换为要安装的已发布 Live Pro 提交哈希或标签（tag）。

```yaml
params:
  version: 0ff6b3bb682d213489813c50d72b72f587d343aa

hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/test-study-1917/discourse-live-pro.git
          - git -C discourse-live-pro checkout LIVE_PRO_REVISION
```

在 Discourse Docker 目录中运行 `./launcher rebuild app`。常规重建会自动执行 Pro 的数据库迁移并编译前端资源。若为源码部署，请将其克隆到 `plugins/discourse-live-pro`，检出相同版本，并按宿主环境常规的依赖安装、数据库迁移与资源编译步骤执行。

如果此前旧版 Live Pro 安装曾替换过 `plugins/live`，请移除该替换步骤，并使用上述固定 Discourse 提交中的内置目录重新构建。数据库无需改动：旧替换安装中的房间与设置属于 `live` 命名空间，恢复后的内置插件会继续沿用这些数据。

## 启用、禁用与回滚

在 **管理 → 插件 → Live Pro → 设置** 中启用 `live_pro_enabled`（默认关闭）。在 Live Pro 自己的设置中配置房间、权限和媒体选项。其房间路径为 `/live-pro/r/<slug>`；内置 Live 仍保留 `/live/r/<slug>` 及原有的 `/voice` 链接。`live_enabled` 独立控制内置 Live；两个插件可在同一站点上单独运行或同时运行。

Pro 会创建自己的默认房间，并使用独立的数据库表、设置项、徽章和通话状态，不会从内置 Live 或旧版替换安装中复制任何数据。如果使用 LiveKit，请配置独立的 [Webhook URL 与房间命名空间](livekit.md)。仅启用 Pro 时，使用 Ctrl/Cmd+D 切换静音、Ctrl/Cmd+E 开关摄像头。两款插件同时启用时，Pro 的这两个组合键需额外按住 Alt（Mac 上为 Option），原组合键仍控制内置 Live。如果两个插件都启用了按键通话（push-to-talk），请保持两者的快捷键不同（Live 默认为空格键 `Space`；Live Pro 默认为 `V`）。如果两个插件共用同一个 LiveKit 项目，请勿将内置插件的房间前缀配置为以保留前缀 `live-pro-` 开头。

如需关闭 Pro，只需禁用 `live_pro_enabled`。这会立即结束所有 Pro 通话，而不会影响内置 Live 或删除已保存的 Pro 房间。如需卸载，请移除克隆 Pro 的 hook 并重新构建容器。若日后可能重新安装，可保留数据库中的 Pro 表；内置 Live 会继续正常使用其自身数据。

## 从上游同步更新

对比当前宿主提交与新宿主提交之间内置插件的差异：

```sh
git -C /path/to/discourse diff 0ff6b3bb682d213489813c50d72b72f587d343aa NEW_HOST_COMMIT -- plugins/live
```

将变更移植到对应的 Live Pro 文件中，并将全局的 Ruby、Ember、存储键和路由标识符转换为 Pro 命名空间。上游迁移文件保留在内置插件中；仅当 Pro 自身的表结构需要变更时才编写 Pro 迁移。检查宿主变更是否影响前端 API、插件注册表以及媒体资源 gem，待测试通过这一新组合后再更新固定的版本哈希。

## 在测试环境校验

同时保留两个插件安装，并准备好宿主的测试数据库、Redis 和浏览器依赖。在宿主代码库根目录下运行：

```sh
RAILS_ENV=test LOAD_PLUGINS=1 bin/rake db:migrate
RAILS_ENV=test LOAD_PLUGINS=1 bin/rake assets:precompile:build
bin/rspec plugins/discourse-live-pro/spec --exclude-pattern 'plugins/discourse-live-pro/spec/system/**/*_spec.rb'
CI=1 bin/rspec \
  plugins/discourse-live-pro/spec/system/admin_live_pro_rooms_spec.rb \
  plugins/discourse-live-pro/spec/system/live_pro_chat_sidebar_spec.rb \
  plugins/discourse-live-pro/spec/system/live_pro_room_chat_panel_spec.rb \
  plugins/discourse-live-pro/spec/system/live_pro_coexistence_spec.rb \
  plugins/discourse-live-pro/spec/system/live_pro_join_muted_spec.rb \
  plugins/discourse-live-pro/spec/system/live_pro_admin_navigation_spec.rb

# 启动 QUnit 的 Rails 服务器前先构建前端包。
RAILS_ENV=test LOAD_PLUGINS=1 script/assemble_ember_build.rb
QUNIT_REUSE_BUILD=1 bin/qunit --standalone --target discourse-live-pro
```

加入测试使用合成麦克风与真实的点对点 WebRTC 连接。如需验证 SFU 部署，还应针对一个临时 LiveKit 服务器运行双浏览器测试：

```sh
CI=1 LIVE_PRO_LIVEKIT_TEST_URL=ws://localhost:7880 bin/rspec \
  plugins/discourse-live-pro/spec/system/live_pro_livekit_spec.rb
```
