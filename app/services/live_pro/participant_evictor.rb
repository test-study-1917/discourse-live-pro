# frozen_string_literal: true

module LivePro
  class ParticipantEvictor
    def self.end_active_calls!
      room_ids = ParticipantTracker.recently_active_room_ids | AgentManager.provider_room_ids
      rooms = Room.where(id: room_ids).index_by(&:id)

      room_ids.each do |room_id|
        room = rooms.fetch(room_id) { Room.new(id: room_id) }
        user_ids =
          ParticipantTracker.human_user_ids(room_id) | ParticipantTracker.resuming_user_ids(room_id)
        user_ids.each do |user_id|
          close_session(room_id, user_id)
          ParticipantTracker.mark_left(room_id, user_id)
          ParticipantTracker.remove(room_id, user_id)
          RoomBroadcaster.publish_kick(room, user_id)
        end

        AgentManager.evict_agents_in_room!(room)
        ParticipantTracker.clear(room_id)
      end
    end

    def self.evict!(room, user_id)
      LivePro::AgentManager.evict!(room: room, user_id: user_id) if user_id.negative?

      session = close_session(room.id, user_id)
      LivePro::ParticipantTracker.mark_left(room.id, user_id)
      LivePro::ParticipantTracker.remove(room.id, user_id)
      LivePro::StageRoles.revoke_session_speaker!(room, user_id) if user_id.positive?

      user = User.find_by(id: user_id)
      LivePro::UserStatusManager.clear_live_pro_status(user) if user

      LivePro::BadgeGranterHooks.on_leave(user, session) if user
      LivePro::RoomBroadcaster.publish_kick(room, user_id)
      LivePro::RoomBroadcaster.publish_participants(room)

      if user_id.positive? && LivePro::ParticipantTracker.pinned_transport(room.id) != "mesh"
        LivePro::Livekit::RoomServiceClient.expel(LivePro::Livekit.room_name(room), user_id.to_s)
      end

      if LivePro::ParticipantTracker.vacant?(room.id)
        LivePro::StageRoles.clear_session_speakers!(room)
      end

      if LivePro::ParticipantTracker.human_user_ids(room.id).empty? &&
           LivePro::AgentManager.provider_room?(room.id)
        LivePro::AgentManager.evict_agents_in_room!(room)
        LivePro::RoomBroadcaster.publish_participants(room)
      end
    end

    def self.evict_unless_authorized!(room, user_id)
      return false if User.find_by(id: user_id)&.guardian&.can_join_live_pro_room?(room)

      evict!(room, user_id)
      true
    end

    def self.expel_unless_authorized!(livekit_room, identity)
      return false if !identity.match?(LivePro::Livekit::RoomServiceClient::HUMAN_IDENTITY)

      room = LivePro::Room.find_by(id: LivePro::Livekit.room_id_from_name(livekit_room))
      if room.nil? || User.find_by(id: identity)&.guardian&.can_join_live_pro_room?(room)
        return false
      end

      LivePro::Livekit::RoomServiceClient.expel(livekit_room, identity)
      true
    end

    def self.evict_unauthorized!(room)
      return if !room.saved_change_to_public?(from: true, to: false)

      connected_user_ids(room).each { |user_id| evict_unless_authorized!(room, user_id) }
      LivePro::AgentManager.reconcile(room)
    end

    def self.connected_user_ids(room)
      LivePro::ParticipantTracker.human_user_ids(room.id) |
        LivePro::ParticipantTracker.resuming_user_ids(room.id) |
        LivePro::Livekit::RoomServiceClient.participant_user_ids(room)
    end
    private_class_method :connected_user_ids

    def self.close_session(room_id, user_id)
      metadata = LivePro::ParticipantTracker.get_metadata(room_id, user_id)
      return unless metadata[:session_id]

      session = LivePro::Session.find_by(id: metadata[:session_id])
      session&.close!
      session
    end
  end
end
