# frozen_string_literal: true

module LivePro
  # Batch the same two group checks as Guardian#can_send_live_pro_file? for rosters.
  # Never trust participant/heartbeat metadata to grant a sender permission.
  class FileTransferEntitlements
    def self.for_users(users)
      users = Array(users).select { |user| user.id > 0 }
      return Set.new unless SiteSetting.live_pro_enabled? && users.present?

      LivePro::MediaEntitlements.user_ids_in_groups(users, SiteSetting.live_pro_allowed_groups_map) &
        LivePro::MediaEntitlements.user_ids_in_groups(
          users,
          SiteSetting.live_pro_file_transfer_allowed_groups_map,
        )
    end
  end
end
