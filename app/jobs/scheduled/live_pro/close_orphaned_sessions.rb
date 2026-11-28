# frozen_string_literal: true

module Jobs
  module LivePro
    class CloseOrphanedSessions < ::Jobs::Scheduled
      every 5.minutes

      def execute(_args)
        return unless SiteSetting.live_pro_enabled && SiteSetting.live_pro_analytics_enabled

        participant_cache = {}
        transport_cache = {}

        ::LivePro::Session.orphaned.find_each do |session|
          participant_ids =
            participant_cache[session.room_id] ||= ::LivePro::ParticipantTracker.user_ids(
              session.room_id,
            )
          next if participant_ids.include?(session.user_id)
          # Lapsed presence with a resumable participant session is most likely
          # a mesh client cut off by an outage, not one that left. LiveKit
          # reports departures itself and resumes through its own token ladder.
          transport =
            transport_cache.fetch(session.room_id) do
              transport_cache[session.room_id] = ::LivePro::ParticipantTracker.pinned_transport(
                session.room_id,
              )
            end
          if transport != "livekit" &&
               ::LivePro::ParticipantTracker.participant_session?(session.room_id, session.user_id)
            next
          end

          left_at =
            ::LivePro::ParticipantTracker.last_heartbeat_at(session.room_id, session.user_id) ||
              Time.current

          session.close!(at: left_at)
          ::LivePro::ParticipantTracker.remove(session.room_id, session.user_id)

          room = ::LivePro::Room.find_by(id: session.room_id)
          if room && ::LivePro::ParticipantTracker.vacant?(room.id)
            ::LivePro::StageRoles.clear_session_speakers!(room)
            ::LivePro::AgentManager.evict_agents_in_room!(room)
          end

          user = User.find_by(id: session.user_id)
          ::LivePro::BadgeGranterHooks.on_leave(user, session) if user
        end
      end
    end
  end
end
