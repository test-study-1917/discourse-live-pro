# frozen_string_literal: true

require "enum_site_setting"

module LivePro
  class HiddenChatChannels < ::EnumSiteSetting
    def self.values
      return [] unless defined?(::Chat::Channel)

      ::Chat::Channel
        .public_channels
        .where(threading_enabled: true)
        .where.not(status: :archived)
        .includes(:chatable)
        .order(:id)
        .map { |channel| { name: channel.title, value: channel.id.to_s } }
    end

    def self.valid_value?(value)
      value.blank? || (value.split("|") - values.pluck(:value)).empty?
    end

    def self.ids
      return [] unless LivePro.enabled? && LivePro::ChatSession.chat_available?
      SiteSetting.live_pro_hidden_chat_channels.split("|").map(&:to_i)
    end

    module ChannelSerializer
      def meta
        data = super
        return data if HiddenChatChannels.ids.exclude?(object.id)

        if scope.live_pro_hidden_chat_manager?
          data[:can_delete_others] = true
          return data
        end

        data[:live_pro_hidden] = true
        data
      end
    end

    module Notifier
      # Filter before Chat publishes live mentions and queues notifications for new or edited messages.
      def list_users_to_notify
        return super if HiddenChatChannels.ids.exclude?(@chat_channel.id)

        recipients, inaccessible, ids = super
        return recipients, inaccessible, ids if ids.empty?

        members = GroupUser.where(group_id: SiteSetting.live_pro_hidden_chat_manager_groups_map)
        managers =
          User
            .where(admin: true)
            .or(User.where(id: members.select(:user_id)))
            .where(id: ids)
            .pluck(:id)
        [recipients.transform_values { |users| users & managers }, inaccessible, managers]
      end
    end

    module Watching
      def send_notifications(membership)
        return if membership.user.guardian.hidden_live_pro_channel_ids.include?(@chat_channel.id)
        super
      end
    end

    module Summary
      private

      def messages_for_threads(data, guardian)
        hidden = guardian.hidden_live_pro_channel_ids
        return super if hidden.empty?

        super.reject { |channel, _| hidden.include?(channel.id) }
      end
    end
  end
end
