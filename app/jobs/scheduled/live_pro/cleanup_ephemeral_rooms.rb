# frozen_string_literal: true

module Jobs
  module LivePro
    class CleanupEphemeralRooms < ::Jobs::Scheduled
      every 5.minutes

      def execute(_args)
        return unless SiteSetting.live_pro_enabled

        ::LivePro::EphemeralRoomManager.cleanup!
      end
    end
  end
end
