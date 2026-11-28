# frozen_string_literal: true

module Jobs
  module LivePro
    class PurgeOldSessions < ::Jobs::Scheduled
      every 1.day

      def execute(_args)
        return unless SiteSetting.live_pro_enabled

        days = SiteSetting.live_pro_session_retention_days
        return if days <= 0

        cutoff = days.days.ago
        ::LivePro::Session.where("created_at < ?", cutoff).in_batches(of: 1000).delete_all
        ::LivePro::CoPresence.where("date < ?", cutoff.to_date).in_batches(of: 1000).delete_all
      end
    end
  end
end
