# frozen_string_literal: true

module LivePro
  class AdminRoomsController < ::Admin::AdminController
    requires_plugin ::LivePro::PLUGIN_NAME

    def index
      rooms = LivePro::Room.includes(:creator, :room_memberships).order(:name).all

      render_serialized rooms, AdminRoomSerializer, root: :rooms
    end

    def show
      room = LivePro::Room.includes(:creator, :room_memberships).find(params[:id])
      render_serialized room, AdminRoomSerializer, root: :room
    end

    def create
      room = LivePro::Room.new(room_params)
      room.creator = current_user

      if room.save
        render_serialized room, AdminRoomSerializer, root: :room, status: :created
      else
        render_json_error room
      end
    end

    def update
      room = LivePro::Room.find(params[:id])

      if room.update(room_params)
        LivePro::StageRoles.sync_room_type_change!(room) if room.saved_change_to_room_type?
        if room.saved_change_to_room_type? || room.saved_change_to_speak_requests_enabled?
          LivePro::DirectoryBroadcaster.broadcast(action: :updated, room: room)
        end
        LivePro::ParticipantEvictor.evict_unauthorized!(room)
        if room.saved_change_to_public? ||
             (room.saved_change_to_name? && room.public? && !room.ephemeral?)
          LivePro::UserStatusManager.refresh_room_statuses(room)
        end
        render_serialized room, AdminRoomSerializer, root: :room
      else
        render_json_error room
      end
    end

    def destroy
      room = LivePro::Room.find(params[:id])
      room.destroy!
      LivePro::AgentManager.evict_agents_in_room!(room)
      head :no_content
    end

    # Emergency lever that force-ends a room's live call: evicts the media
    # session from the SFU, unpins the transport so the next join re-resolves
    # against current settings, and sends every participant the same per-user
    # `kicked` message a room-level kick uses — the client handler already
    # forces a clean leave, so no new client message types are needed.
    def end_call
      room = LivePro::Room.find(params[:id])
      participant_ids = LivePro::ParticipantTracker.user_ids(room.id)

      LivePro::StageRoles.clear_session_speakers!(room)
      LivePro::AgentManager.evict_agents_in_room!(room)
      participant_ids.each { |user_id| LivePro::RoomBroadcaster.publish_kick(room, user_id) }

      head :no_content
    end

    private

    def room_params
      permitted =
        params.require(:room).permit(
          :name,
          :slug,
          :description,
          :public,
          :max_participants,
          :room_type,
          :speak_requests_enabled,
          :video_enabled,
          :livekit_enabled,
          :chat_channel_id,
          :chat_idle_minutes,
          :max_quality_profile,
        )
      if permitted.key?(:room_type)
        permitted[:room_type] = LivePro::Room.room_type_from_name!(permitted[:room_type])
      end
      if permitted.key?(:max_quality_profile)
        permitted[:max_quality_profile] = LivePro::Room::QUALITY_PROFILES[
          permitted[:max_quality_profile].to_s
        ]
      end
      permitted
    end
  end
end
