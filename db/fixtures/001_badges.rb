# frozen_string_literal: true

live_pro_badge_group = "Live Pro"
live_pro_badges_enabled = SiteSetting.live_pro_enabled && SiteSetting.live_pro_badges_enabled

BadgeGrouping.seed(:name) do |g|
  g.name = live_pro_badge_group
  g.default_position = 15
end

live_pro_grouping = BadgeGrouping.find_by(name: live_pro_badge_group)

duration_sql = "EXTRACT(EPOCH FROM (COALESCE(left_at, CURRENT_TIMESTAMP) - joined_at))"

co_presence_distinct_partners = lambda { |min_count| <<~SQL }
    SELECT uid user_id, current_timestamp granted_at FROM (
      SELECT user_id_1 AS uid, user_id_2 AS partner_id
      FROM live_pro_co_presences
      GROUP BY user_id_1, user_id_2
      HAVING SUM(total_seconds) >= 300
      UNION ALL
      SELECT user_id_2 AS uid, user_id_1 AS partner_id
      FROM live_pro_co_presences
      GROUP BY user_id_2, user_id_1
      HAVING SUM(total_seconds) >= 300
    ) sub
    GROUP BY uid
    HAVING COUNT(*) >= #{min_count}
  SQL

co_presence_with_one_partner = lambda { |min_seconds| <<~SQL }
    SELECT DISTINCT uid user_id, current_timestamp granted_at FROM (
      SELECT user_id_1 AS uid
      FROM live_pro_co_presences
      GROUP BY user_id_1, user_id_2
      HAVING SUM(total_seconds) >= #{min_seconds}
      UNION ALL
      SELECT user_id_2 AS uid
      FROM live_pro_co_presences
      GROUP BY user_id_1, user_id_2
      HAVING SUM(total_seconds) >= #{min_seconds}
    ) sub
  SQL

loyalty_query = lambda { |min_days| <<~SQL }
    SELECT DISTINCT user_id, current_timestamp granted_at FROM (
      SELECT user_id, room_id
      FROM live_pro_sessions
      GROUP BY user_id, room_id
      HAVING COUNT(DISTINCT DATE(joined_at)) >= #{min_days}
    ) sub
  SQL

# -- Welcome (instant) --

Badge.seed(:name) do |b|
  b.name = "Live Pro Mic Check"
  b.default_icon = "microphone"
  b.badge_type_id = BadgeType::Bronze
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

# -- Airtime (scheduled) --

{
  "Live Pro Rookie" => [BadgeType::Bronze, 1.hour.to_i],
  "Live Pro Chatterbox" => [BadgeType::Silver, 10.hours.to_i],
  "Live Pro Silver Tongue" => [BadgeType::Gold, 100.hours.to_i],
}.each do |name, (type, threshold)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = "clock"
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = <<~SQL
      SELECT user_id, current_timestamp granted_at
      FROM live_pro_sessions
      GROUP BY user_id
      HAVING SUM(#{duration_sql}) >= #{threshold}
    SQL
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Networker (instant: Icebreaker, scheduled: Social Butterfly, Life of the Party) --

Badge.seed(:name) do |b|
  b.name = "Live Pro Icebreaker"
  b.default_icon = "handshake"
  b.badge_type_id = BadgeType::Bronze
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

{
  "Live Pro Social Butterfly" => [BadgeType::Silver, 10],
  "Live Pro Life of the Party" => [BadgeType::Gold, 50],
}.each do |name, (type, count)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = "users"
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = co_presence_distinct_partners.call(count)
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Bonding (scheduled) --

{
  "Live Pro Familiar Face" => [BadgeType::Bronze, 2.hours.to_i],
  "Live Pro Inner Circle" => [BadgeType::Silver, 10.hours.to_i],
  "Live Pro Partners in Crime" => [BadgeType::Gold, 50.hours.to_i],
}.each do |name, (type, threshold)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = "user-group"
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = co_presence_with_one_partner.call(threshold)
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Exploration (scheduled) --

{
  "Live Pro Explorer" => [BadgeType::Bronze, 5],
  "Live Pro Nomad" => [BadgeType::Silver, 20],
  "Live Pro Omnipresent" => [BadgeType::Gold, 50],
}.each do |name, (type, count)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = "compass"
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = <<~SQL
      SELECT s.user_id, current_timestamp granted_at
      FROM live_pro_sessions s
      JOIN live_pro_rooms r ON r.id = s.room_id AND NOT r.ephemeral
      GROUP BY s.user_id
      HAVING COUNT(DISTINCT s.room_id) >= #{count}
    SQL
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Loyalty (scheduled) --

{
  "Live Pro Patron" => [BadgeType::Bronze, 10],
  "Live Pro Barfly" => [BadgeType::Silver, 30],
  "Live Pro The Mayor" => [BadgeType::Gold, 100],
}.each do |name, (type, days)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = "calendar"
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = loyalty_query.call(days)
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Hosting (instant: Host, scheduled: Crowd Puller, Master of Ceremonies) --

Badge.seed(:name) do |b|
  b.name = "Live Pro Host"
  b.default_icon = "house"
  b.badge_type_id = BadgeType::Bronze
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

{
  "Live Pro Crowd Puller" => [BadgeType::Silver, 50, "bullhorn"],
  "Live Pro Master of Ceremonies" => [BadgeType::Gold, 500, "star"],
}.each do |name, (type, count, icon)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = icon
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = <<~SQL
      SELECT r.creator_id user_id, current_timestamp granted_at
      FROM live_pro_rooms r
      JOIN live_pro_sessions s ON s.room_id = r.id AND s.user_id <> r.creator_id
      WHERE NOT r.ephemeral
      GROUP BY r.creator_id
      HAVING COUNT(DISTINCT s.user_id) >= #{count}
    SQL
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Inviting (instant: Plus One, scheduled: Connector, People Magnet) --

Badge.seed(:name) do |b|
  b.name = "Live Pro Plus One"
  b.default_icon = "user-plus"
  b.badge_type_id = BadgeType::Bronze
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

{
  "Live Pro Connector" => [BadgeType::Silver, 10, "circle-nodes"],
  "Live Pro People Magnet" => [BadgeType::Gold, 50, "magnet"],
}.each do |name, (type, count, icon)|
  Badge.seed(:name) do |b|
    b.name = name
    b.default_icon = icon
    b.badge_type_id = type
    b.multiple_grant = false
    b.target_posts = false
    b.show_posts = false
    b.query = <<~SQL
      SELECT invited_by_id user_id, current_timestamp granted_at
      FROM live_pro_invites
      WHERE redeemed_at IS NOT NULL
      GROUP BY invited_by_id
      HAVING COUNT(DISTINCT user_id) >= #{count}
    SQL
    b.auto_revoke = false
    b.default_badge_grouping_id = live_pro_grouping.id
    b.trigger = Badge::Trigger::None
    b.default_enabled = live_pro_badges_enabled
    b.default_allow_title = type == BadgeType::Gold
    b.system = true
  end
end

# -- Standalone --

Badge.seed(:name) do |b|
  b.name = "Live Pro Night Owl"
  b.default_icon = "moon"
  b.badge_type_id = BadgeType::Bronze
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

Badge.seed(:name) do |b|
  b.name = "Live Pro Early Bird"
  b.default_icon = "sun"
  b.badge_type_id = BadgeType::Bronze
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

Badge.seed(:name) do |b|
  b.name = "Live Pro Packed House"
  b.default_icon = "people-group"
  b.badge_type_id = BadgeType::Silver
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

Badge.seed(:name) do |b|
  b.name = "Live Pro Weekend Warrior"
  b.default_icon = "calendar-week"
  b.badge_type_id = BadgeType::Silver
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = <<~SQL
    SELECT user_id, current_timestamp granted_at
    FROM live_pro_sessions
    WHERE EXTRACT(DOW FROM joined_at) IN (0, 6)
    GROUP BY user_id
    HAVING SUM(#{duration_sql}) >= #{5.hours.to_i}
  SQL
  b.auto_revoke = false
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.system = true
end

Badge.seed(:name) do |b|
  b.name = "Live Pro Marathoner"
  b.default_icon = "trophy"
  b.badge_type_id = BadgeType::Gold
  b.multiple_grant = false
  b.target_posts = false
  b.show_posts = false
  b.query = nil
  b.default_badge_grouping_id = live_pro_grouping.id
  b.trigger = Badge::Trigger::None
  b.default_enabled = live_pro_badges_enabled
  b.default_allow_title = true
  b.system = true
end

LivePro::BadgeGranterHooks.disable_all! unless live_pro_badges_enabled
