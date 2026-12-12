# frozen_string_literal: true

module LivePro
  class UserStatusManager
    # Bundled Live clears its studio_microphone and zzz statuses by emoji.
    EMOJI = "headphones"
    AFK_EMOJI = "sleeping"
    OWNERS_KEY = "live-pro:status_owners"
    # Don't clear a status set by a join that raced the sweep's liveness snapshot.
    STALE_GRACE_PERIOD = 30.seconds

    def self.set_live_pro_status(user, room)
      return if user.bot?
      return unless SiteSetting.enable_user_status && SiteSetting.live_pro_auto_status_enabled
      return if user.has_status? && !live_pro_status_active?(user)

      set_status(user, status_description(room), EMOJI)
    end

    def self.set_afk_status(user, room)
      return if user.bot?
      return unless SiteSetting.enable_user_status && live_pro_status_active?(user)

      set_status(user, status_description(room, afk: true), AFK_EMOJI)
    end

    def self.clear_live_pro_status(user)
      return unless SiteSetting.enable_user_status

      clear_status(user, Discourse.redis.hget(OWNERS_KEY, user.id))
    end

    def self.clear_stale_statuses(live_user_ids)
      return unless SiteSetting.enable_user_status

      owners = Discourse.redis.hgetall(OWNERS_KEY).except(*live_user_ids.map(&:to_s))
      clear_statuses(owners, before: STALE_GRACE_PERIOD.ago)
    end

    def self.clear_all!
      clear_statuses(Discourse.redis.hgetall(OWNERS_KEY), before: Time.current)
    end

    def self.live_pro_status_active?(user)
      owned_status?(user.user_status, Discourse.redis.hget(OWNERS_KEY, user.id))
    end

    private_class_method def self.clear_statuses(owners, before:)
      users = User.where(id: owners.keys).includes(:user_status).index_by { |user| user.id.to_s }
      owners.each do |user_id, owner|
        user = users[user_id]
        if user.nil?
          Discourse.redis.hdel(OWNERS_KEY, user_id)
          next
        end
        next if user.user_status&.set_at&.after?(before)

        clear_status(user, owner)
      end
    end

    private_class_method def self.clear_status(user, owner)
      Discourse.redis.hdel(OWNERS_KEY, user.id)
      status = user.user_status
      return unless owned_status?(status, owner)

      deleted =
        UserStatus.where(
          user_id: user.id,
          set_at: status.set_at,
          description: status.description,
          emoji: status.emoji,
          ends_at: nil,
        ).delete_all
      return if deleted.zero?

      user.reset_user_status
      user.publish_user_status(nil)
    end

    private_class_method def self.owned_status?(status, owner)
      status && status.ends_at.nil? && owner == status_marker(status)
    end

    private_class_method def self.status_marker(status)
      [status.set_at.iso8601(6), status.emoji, status.description].join(":")
    end

    def self.refresh_room_statuses(room)
      return unless SiteSetting.enable_user_status && SiteSetting.live_pro_auto_status_enabled

      user_ids = LivePro::ParticipantTracker.human_user_ids(room.id)
      return if user_ids.empty?

      live_pro_description = status_description(room)
      afk_description = status_description(room, afk: true)

      User
        .where(id: user_ids)
        .includes(:user_status, :user_option)
        .each do |user|
          next unless live_pro_status_active?(user)

          update_owned_status(user, live_pro_description, afk_description)
        end
    end

    def self.refresh_active_room_statuses
      return unless SiteSetting.enable_user_status && SiteSetting.live_pro_auto_status_enabled

      owned_ids = Discourse.redis.hkeys(OWNERS_KEY).map(&:to_i)
      return if owned_ids.empty?

      room_ids = LivePro::ParticipantTracker.recently_active_room_ids
      return if room_ids.empty?

      rooms = LivePro::Room.public_rooms.persistent.where(id: room_ids).to_a
      return if rooms.empty?

      owned_set = owned_ids.to_set
      states = LivePro::ParticipantTracker.room_states(rooms.map(&:id))
      descriptions_by_user_id = {}

      rooms.each do |room|
        state = states[room.id]
        next unless state

        target_ids =
          state.participant_ids.select do |user_id|
            user_id.positive? && owned_set.include?(user_id)
          end
        next if target_ids.empty?

        descriptions = [status_description(room), status_description(room, afk: true)]
        target_ids.each { |user_id| descriptions_by_user_id[user_id] = descriptions }
      end

      return if descriptions_by_user_id.empty?

      User
        .where(id: descriptions_by_user_id.keys)
        .includes(:user_status, :user_option)
        .each do |user|
          next unless live_pro_status_active?(user)

          live_pro_description, afk_description = descriptions_by_user_id[user.id]
          update_owned_status(user, live_pro_description, afk_description)
        end
    end

    private_class_method def self.update_owned_status(user, live_pro_description, afk_description)
      status = user.user_status
      description = status.emoji == AFK_EMOJI ? afk_description : live_pro_description
      set_status(user, description, status.emoji)
    end

    # Statuses are visible site-wide, so a room's name only appears when every
    # potential status viewer can also see the room.
    private_class_method def self.room_name_visible_site_wide?(room)
      return false unless room.public? && !room.ephemeral? && SiteSetting.live_pro_enabled?

      if SiteSetting.login_required
        return SiteSetting.live_pro_allowed_groups_map.intersect?(all_logged_in_groups)
      end

      SiteSetting.live_pro_allowed_groups_map.include?(Group::AUTO_GROUPS[:anonymous_users])
    end

    private_class_method def self.all_logged_in_groups
      @all_logged_in_groups ||= [
        Group::AUTO_GROUPS[:everyone],
        Group::AUTO_GROUPS[:logged_in_users],
        Group::AUTO_GROUPS[:trust_level_0],
      ].freeze
    end

    private_class_method def self.status_description(room, afk: false)
      prefix = afk ? "afk_" : ""
      if room_name_visible_site_wide?(room)
        return I18n.t("live_pro.user_status.#{prefix}in_room", room_name: room.name)
      end

      I18n.t("live_pro.user_status.#{prefix}in_private_room")
    end

    private_class_method def self.set_status(user, description, emoji)
      status = user.user_status
      if status && status.ends_at.nil? && status.description == description && status.emoji == emoji
        return
      end

      user.set_status!(description, emoji)
      Discourse.redis.hset(OWNERS_KEY, user.id, status_marker(user.user_status))
    end
  end
end
