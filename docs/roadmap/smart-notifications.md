# 智能通知（Smart Notifications）

## 概述

当用户的常联系语音好友加入房间时向用户发出提醒。利用分析系统（参见 `analytics.md`）中的共同在线（co-presence）数据来判断联系人之间的互动紧密度。

## 前置条件

- 会话追踪（统计分析第一阶段）—— `live_sessions` 表。
- 共同在线追踪（统计分析第二阶段）—— `live_co_presences` 表。

## “你的常联系好友加入了房间”

**触发时机：** 用户加入一个房间。

**处理逻辑（位于 `RoomsController#join` 中记录会话之后）：**

1. 从 `live_co_presences` 查询该加入用户的最常联系好友（带缓存，见下文）。
2. 遍历每一位当前处于在线状态（Discourse 在线状态）但**尚未**处于任何实时房间内的常联系好友：
   - 检查加入者刚刚进入的房间是否是该好友常去的房间（来自 `live_sessions` 聚合结果，同样带缓存）。
   - 如果两个条件同时满足（强关系 + 熟悉房间），则发送通知。

**通知内容示例：**
> 「Alice 加入了 Watercooler —— 你们本月已经一起聊过 12 次了」

**投递方式：** 通过 Discourse MessageBus 推送至该联系人的浏览器 → 渲染为带有“加入”操作按钮的 Toast 通知。

## 缓存策略

每次有人加入房间时实时计算最常联系好友和常去房间开销过大。

- **每位用户的常联系好友：** 在 Redis 中缓存为有序集合 `live:contacts:{user_id}`，分值（score）为过去 30 天聚合的 `total_seconds`。通过定时任务每小时刷新一次，或在 `UpdateCoPresence` 运行时使缓存失效。
- **每位用户的常去房间：** 缓存为 `live:frequent_rooms:{user_id}`。每日刷新一次或在会话结束时刷新。
- **通知冷却时间：** 每小时内对同一联系人最多向同一用户通知一次。在 Redis 中记录为 `live:notified:{user_id}:{contact_id}`，TTL 设为 1 小时。

## 触发阈值

并非所有共同在线记录都应触发通知。最低阈值如下：

- **最短共同在线时长：** 回溯窗口内累计不少于 30 分钟（避免一次性偶遇产生噪音通知）。
- **最少共同会话次数：** 回溯窗口内不少于 3 次（避免单次超长通话拉偏结果）。
- **近期回溯窗口：** 30 天（仅统计 `date >= today - 30 days` 的共同在线记录 —— 久未联系的关系会自然淡出）。
- **房间熟悉度：** 该联系人在过去 30 天内至少访问过该房间两次（不针对陌生房间发通知）。

所有阈值均可通过站点设置进行配置。

## 站点设置

```yaml
live_smart_notifications_enabled:
  default: true

live_co_presence_min_seconds:
  default: 1800
  description: "在被纳入通知考量之前的最短共同在线时长（秒）"

live_co_presence_min_sessions:
  default: 3

live_smart_notification_cooldown_minutes:
  default: 60
  min: 10
  max: 1440
```

## 用户偏好设置

用户可在 Discourse 通知偏好设置（或 Live 专属设置分区）中控制通知行为：

- **开启/关闭** 智能房间通知（默认：开启）。
- **勿扰时段** —— 遵循 Discourse 现有的勿扰模式（Do Not Disturb）设置。

首个版本暂不提供按联系人粒度的单独开关 —— 仅支持全局开启或关闭。

## 实现计划

1. 在加入房间流程中实现通知逻辑。
2. 为常联系好友和常去房间添加 Redis 缓存。
3. 添加通知冷却机制。
4. 添加用户偏好开关。
5. 前端实现带“加入”操作按钮的 Toast 通知。

## 隐私考量

- 智能通知遵循 Discourse 现有的屏蔽/忽略机制 —— 如果用户 A 已屏蔽或忽略用户 B，双方任意方向均不会收到通知。
- 共同在线数据是对称的 —— 如果 Alice 能将 Bob 视为常联系好友，Bob 也同样能看到 Alice，不存在单向静默追踪他人的可能。
