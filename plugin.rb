# frozen_string_literal: true

# name: discourse-live-pro
# about: Voice and video rooms powered by WebRTC inside Discourse
# version: 0.1
# authors: Discourse Contributors
# url: https://github.com/test-study-1917/discourse-live-pro

require "discourse_voice_assets"

# The large media assets (wasm engines, ML models, vendored SDK bundles) ship
# in the discourse_voice_assets gem under stable filenames. Link its vendor
# tree into the plugin's public dir — gitignored, rebuilt on every boot — at a
# gem-version-stamped path: /plugins/ assets are cached long-term as
# immutable, so the versioned URL is what busts caches on a gem bump. The
# client learns the current base path from the site serializer.
live_pro_javascripts_dir = File.join(__dir__, "public", "javascripts")
FileUtils.mkdir_p(live_pro_javascripts_dir)
Dir
  .children(live_pro_javascripts_dir)
  .each do |entry|
    if entry != DiscourseVoiceAssets::VERSION
      FileUtils.rm_rf(File.join(live_pro_javascripts_dir, entry))
    end
  end
Discourse::Utils.atomic_ln_s(
  DiscourseVoiceAssets.vendor_path,
  File.join(live_pro_javascripts_dir, DiscourseVoiceAssets::VERSION),
)

enabled_site_setting :live_pro_enabled

register_svg_icon "microphone-lines"
register_svg_icon "lock"
register_svg_icon "phone"
register_svg_icon "waveform"
register_svg_icon "ear-listen"
register_svg_icon "volume-high"
register_svg_icon "microphone"
register_svg_icon "microphone-slash"
register_svg_icon "volume-xmark"
register_svg_icon "walkie-talkie"
register_svg_icon "discourse-sparkles"
register_svg_icon "keyboard"
register_svg_icon "phone-slash"
register_svg_icon "phone-volume"
register_svg_icon "podcast"
register_svg_icon "handshake"
register_svg_icon "users"
register_svg_icon "user-group"
register_svg_icon "compass"
register_svg_icon "calendar"
register_svg_icon "house"
register_svg_icon "bullhorn"
register_svg_icon "star"
register_svg_icon "moon"
register_svg_icon "sun"
register_svg_icon "people-group"
register_svg_icon "calendar-week"
register_svg_icon "trophy"
register_svg_icon "clock"
register_svg_icon "video"
register_svg_icon "video-slash"
register_svg_icon "display"
register_svg_icon "expand"
register_svg_icon "compress"
register_svg_icon "far-comment"
register_svg_icon "comment-slash"
register_svg_icon "paper-plane"
register_svg_icon "xmark"
register_svg_icon "up-right-from-square"
register_svg_icon "person-chalkboard"
register_svg_icon "table-cells"
register_svg_icon "wand-magic-sparkles"
register_svg_icon "circle-check"
register_svg_icon "circle-xmark"
register_svg_icon "triangle-exclamation"
register_svg_icon "hand"
register_svg_icon "check"
register_svg_icon "record-vinyl"
register_svg_icon "flag"
register_svg_icon "thumbs-up"
register_svg_icon "thumbs-down"
register_svg_icon "ban"
register_svg_icon "user-plus"
register_svg_icon "circle-nodes"
register_svg_icon "magnet"
register_svg_icon "copy"
register_svg_icon "closed-captioning"
register_svg_icon "far-closed-captioning"
register_svg_icon "stop"
register_svg_icon "far-file-lines"
register_svg_icon "stethoscope"
register_svg_icon "network-wired"
register_svg_icon "arrow-right-arrow-left"
register_svg_icon "server"
register_asset "stylesheets/common/live-pro.scss"
register_asset "stylesheets/common/live-pro-room-page.scss"
register_asset "stylesheets/common/live-pro-chat.scss"
register_asset "stylesheets/common/live-pro-onebox.scss"
register_asset "stylesheets/common/live-pro-admin.scss", :admin

add_admin_route "live_pro.admin.title", "discourse-live-pro", use_new_show_route: true

require_relative "lib/live_pro"
require_relative "lib/live_pro/hidden_chat_channels"

after_initialize do
  register_stat("live_pro_users", expose_via_api: true) { LivePro::Statistics.about_users }

  register_seedfu_fixtures(File.join(__dir__, "db", "fixtures"))

  require_relative "lib/live_pro/user_extension"

  Discourse::Application.routes.append { mount ::LivePro::Engine, at: "/live-pro" }

  reloadable_patch do
    Guardian.prepend LivePro::GuardianExtension
    User.include LivePro::UserExtension
  end

  if defined?(::Chat)
    register_modifier(:chat_channel_fetcher_category_channels_query) do |relation, guardian|
      ids = guardian.hidden_live_pro_channel_ids
      ids.empty? ? relation : relation.where.not(chat_channels: { id: ids })
    end

    reloadable_patch do
      Chat::ChannelSerializer.prepend LivePro::HiddenChatChannels::ChannelSerializer
      Chat::Notifier.prepend LivePro::HiddenChatChannels::Notifier
      Jobs::Chat::NotifyWatching.prepend LivePro::HiddenChatChannels::Watching
      UserNotifications.prepend LivePro::HiddenChatChannels::Summary
    end
  end

  register_reviewable_type ReviewableLiveProUser
  # Discourse's notification enum reserves 1000 for bundled Live.
  Notification.types[:live_pro_invitation] = 1001

  register_notification_visibility_rule(types: [:live_pro_invitation]) do |guardian|
    room_id = Notification::Feed.data_id("room_id")
    rooms = LivePro::Room.visible_to(guardian).unscope(where: :ephemeral)

    Notification::Feed.exists(rooms.where("live_pro_rooms.id = #{room_id}"))
  end

  # Chat snapshots the hashtag orderings into Site.markdown_additional_options
  # at its own after_initialize, which runs before this one (plugins load
  # alphabetically) — refresh it so chat transcripts quoted inside posts can
  # cook room hashtags too. The snapshot also bakes in each source's enabled?
  # state, so it must be refreshed again when live_pro_enabled toggles.
  def self.refresh_chat_hashtag_configurations
    return unless defined?(::Chat) && Site.markdown_additional_options["chat"]

    Site.markdown_additional_options["chat"][
      :hashtag_configurations
    ] = HashtagAutocompleteService.contexts_with_ordered_types
  end

  # Preserve the meaning of existing bare hashtags when both plugins are on.
  register_hashtag_data_source(LivePro::RoomHashtagDataSource)
  register_hashtag_type_priority_for_context("live-pro-room", "chat-composer", 140)
  register_hashtag_type_priority_for_context("live-pro-room", "topic-composer", 4)
  refresh_chat_hashtag_configurations

  reloadable_patch do
    Oneboxer.register_local_handler("live_pro/page") do |url, route|
      LivePro::OneboxHandler.handle(url, route)
    end

    InlineOneboxer.register_local_handler("live_pro/page") do |url, route|
      LivePro::InlineOneboxHandler.handle(url, route)
    end
  end

  # Gates the user-card call button: the viewer needs the direct-call
  # permission and the target must be callable by them — live-pro-room access,
  # not the viewer themselves or a bot, and not screened out by the target's
  # mute, ignore, or personal message preferences.
  add_to_serializer(
    :user_card,
    :live_pro_can_call,
    include_condition: -> { scope.can_start_live_pro_call? },
  ) { scope.can_call_live_pro_user?(object) }

  add_to_serializer(:current_user, :live_pro_can_send_files) { scope.can_send_live_pro_file? }
  add_to_serializer(:current_user, :live_pro_can_start_call) { scope.can_start_live_pro_call? }

  add_to_serializer(:site, :live_pro_hidden_chat_enabled) do
    LivePro::HiddenChatChannels.ids.present?
  end

  add_to_serializer(:site, :live_pro_file_transfers_available) do
    SiteSetting.live_pro_enabled? && SiteSetting.live_pro_file_transfer_allowed_groups_map.present?
  end

  add_to_serializer(:current_user, :live_pro_can_record_locally) do
    scope.can_record_live_pro_locally?
  end

  # Lets the client decide whether to render the rooms sidebar for anonymous
  # visitors without exposing the configured group ids.
  add_to_serializer(:site, :live_pro_public_access) { scope.live_pro_public_access? }

  # Base URL for the gem-vendored media assets (see the symlink setup above).
  # Version-stamped so a gem bump busts the immutable /plugins/ caches; the
  # client builds every asset URL from this, so filenames can stay stable.
  add_to_serializer(:site, :live_pro_assets_path) do
    "/plugins/discourse-live-pro/javascripts/#{DiscourseVoiceAssets::VERSION}"
  end

  # Gates the room-form SFU checkbox only — the client never needs the policy
  # enum itself, and a live room's transport is learned at join, not here.
  add_to_serializer(:site, :live_pro_livekit_per_room_available) do
    SiteSetting.live_pro_livekit_room_policy == "per_room" && LivePro::Livekit.configured?
  end

  # Gates the room-form media checkbox: with neither capability granted to any
  # group, a room-level media toggle would decide nothing. The per-user rights
  # themselves ride on each room's serialization instead.
  add_to_serializer(:site, :live_pro_video_available) do
    SiteSetting.live_pro_video_allowed_groups.present? ||
      SiteSetting.live_pro_screen_share_allowed_groups.present?
  end

  add_to_serializer(:site, :live_pro_reaction_emojis) { LivePro::Reactions.emojis }
  add_to_serializer(:site, :live_pro_reactions_allow_any_emoji) do
    LivePro::Reactions.allow_any_emoji?
  end

  LivePro::DefaultRoomSeeder.ensure!
  LivePro::AgentBot.ensure!

  add_to_serializer(:site, :live_pro_livekit_agent_bot_id) do
    LivePro::AgentBot.user&.id if scope.can_invite_live_pro_agents? && LivePro::AgentBot.available?
  end

  # This can't live in the on(:site_setting_changed) handler below: plugin
  # event handlers are skipped while the plugin is disabled, which silently
  # covers the disabling transition itself.
  on_enabled_change do |_old_value, new_value|
    if new_value
      LivePro::DefaultRoomSeeder.ensure!
      LivePro::AgentBot.ensure!
      LivePro::BadgeGranterHooks.enable_all! if SiteSetting.live_pro_badges_enabled
    end
    unless new_value
      LivePro::BadgeGranterHooks.disable_all!
      LivePro::ParticipantEvictor.end_active_calls!
      LivePro::UserStatusManager.clear_all!
    end

    refresh_chat_hashtag_configurations
  end

  on(:user_destroyed) do |user|
    # Sessions are analytics history and survive user deletion (the stats
    # endpoints tolerate the dangling user_id). Rooms must stay owned, so
    # they move to the system user; the roster and per-pair contact rows are
    # meaningless without the user.
    LivePro::Room.where(creator_id: user.id).update_all(creator_id: Discourse.system_user.id)
    LivePro::RoomMembership.where(user_id: user.id).delete_all
    LivePro::CoPresence.where("user_id_1 = :id OR user_id_2 = :id", id: user.id).delete_all
  end

  on(:site_setting_changed) do |name, _old_value, new_value|
    if name.to_sym == :live_pro_livekit_agent_enabled
      new_value ? LivePro::AgentBot.ensure! : LivePro::AgentManager.stop_all!
    end
    if name.to_sym == :live_pro_badges_enabled
      LivePro::BadgeGranterHooks.enable_all! if new_value
      LivePro::BadgeGranterHooks.disable_all! unless new_value
    end

    if name.to_sym == :live_pro_auto_status_enabled && !new_value
      LivePro::UserStatusManager.clear_all!
    end
    LivePro::UserStatusManager.clear_all! if name.to_sym == :enable_user_status && new_value
    if %i[live_pro_allowed_groups login_required].include?(name.to_sym)
      LivePro::UserStatusManager.refresh_active_room_statuses
    end

    # Surface a bad URL or key pair on the admin status panel within seconds
    # of saving, not at the first user's failed join.
    livekit_settings = %i[
      live_pro_livekit_url
      live_pro_livekit_api_key
      live_pro_livekit_api_secret
      live_pro_livekit_room_policy
      live_pro_livekit_mesh_fallback
    ]
    Jobs.enqueue(:live_pro_livekit_probe) if livekit_settings.include?(name.to_sym)
  end
end
