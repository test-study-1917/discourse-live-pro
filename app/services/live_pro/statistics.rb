# frozen_string_literal: true

module LivePro
  class Statistics
    def self.about_users
      return {} unless SiteSetting.live_pro_enabled && SiteSetting.live_pro_analytics_enabled

      { "7_days": LivePro::Session.where("joined_at > ?", 7.days.ago).distinct.count(:user_id) }
    end
  end
end
