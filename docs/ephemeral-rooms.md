# 临时房间 —— 后端接口约定

临时房间（Ephemeral rooms）是由**其他功能**创建的短期 `LivePro::Room` 记录，而非由用户填写房间表单创建：例如用户间直接呼叫的底层支撑房间，或由集成功能（如活动/直播插件）在活动期间临时拉起的房间。本文档是调用方代码的接口约定说明；Live 插件自身不提供任何用户可见的临时房间入口。

## 「临时（ephemeral）」会改变什么 —— 又不会改变什么

`ephemeral` 是一个**生命周期**标记，与 `room_type`（`open`/`stage`）正交：直接呼叫通常是临时的 *open*（开放）房间，而活动舞台则是临时的 *stage*（舞台）房间。

临时房间具有以下特性：

- **绝不会出现在任何发现界面中**：房间目录（`GET /live-pro/rooms`）、`/live-pro/rooms/index` 上的目录 MessageBus 广播以及标签（hashtag）自动补全与渲染均会将其排除。谁创建该房间，谁就负责将其呈现给目标用户。
- **不能通过房间 API 创建**：`RoomsController` 和管理员房间控制器均不允许传入 `ephemeral` 属性。唯一创建入口是 `LivePro::EphemeralRoomManager.create!`。
- **不计入** `live_pro_max_rooms_per_user` 限额（房间是由系统功能*替*用户创建的），也不会使默认房间播种器认为「已存在房间」。
- **闲置超时后自动回收**：当房间空置时间超过 `live_pro_ephemeral_room_ttl_minutes` 后会被自动清理（见下文「生命周期」）。

除此之外，其余行为与普通房间完全一致：`show`、`join`/`leave`、心跳、信令、LiveKit 传输模式解析、聊天会话、录制以及房间管理均照常工作，且适用标准的 Guardian 权限规则（`public` 或成员资格控制加入权限；工作人员/创建者/版主拥有管理权限）。`/live-pro/r/:slug` 页面可以正常渲染临时房间，因此调用方只需直接将用户链接到该页面即可。

## 创建临时房间

```ruby
# 直接呼叫：双方均为版主，因此通话过程中任意一方都可以邀请更多人加入
# （邀请功能属于版主权限）。
room =
  LivePro::EphemeralRoomManager.create!(
    creator: caller,
    name: "Call",
    moderators: [callee],
  )

# 活动房间：主持人管理房间，观众为普通成员。
room =
  LivePro::EphemeralRoomManager.create!(
    creator: host,
    name: event.title,
    public: true,
    room_type: LivePro::Room::ROOM_TYPE_STAGE,
    members: attendees,
  )
```

- 创建者始终获得版主成员资格（标准房间行为）。
- `moderators:` 传入的用户获得版主成员资格；`members:` 传入的用户获得普通参与者成员资格。同时出现在两个列表中的用户保留版主身份。
- 任何其他 `LivePro::Room` 属性（`public`、`video_enabled`、`max_participants`、`livekit_enabled` 等）均可作为关键字参数透传。
- Slug 会自动附加随机后缀（`call-a1b2c3d4`），因此通用名称绝不会与现有房间冲突——请勿依赖可预测的 slug，而应保存房间的 `id`（或返回的记录对象）。

## 生命周期

定时任务（每 5 分钟运行一次）会遍历所有临时房间：

- 有在线参与者的房间会刷新其 `last_occupied_at` 时间戳。
- 空置时长超过 `live_pro_ephemeral_room_ttl_minutes`（默认 30 分钟，从 `last_occupied_at` 起算；若从未有人加入过，则从 `created_at` 起算）的房间会被销毁，同时清理其 LiveKit 房间和 Redis 在线状态。

使用 TTL 而非「无人即删」的原因在于：允许创建房间与首位用户加入之间存在时间间隔，也容忍通话中所有人的在线状态同时短暂掉线的情况。因此调用方必须将临时房间视为**一次性资源**：保存其 `id`，不要假设它会一直存在，并做好通话结束一段时间后访问返回 404 的准备。若调用方提前结束使用某个房间（例如呼叫被拒、活动取消），可通过 `LivePro::EphemeralRoomManager.destroy!(room)` 立即销毁，该方法会执行同样完整的清理流程。

## 区分临时房间与持久房间

- Ruby：`room.ephemeral?`，以及 `LivePro::Room.ephemeral` / `LivePro::Room.persistent` 作用域（scope）。
- 序列化后的房间对象（`LivePro::RoomSerializer`）携带 `ephemeral` 属性，客户端代码可据此进行分支处理。
