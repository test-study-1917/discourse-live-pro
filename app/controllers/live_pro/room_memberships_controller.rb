# frozen_string_literal: true

module LivePro
  class RoomMembershipsController < ApplicationController
    before_action :load_room

    def index
      guardian.ensure_can_manage_live_pro_room!(@room)
      render_serialized @room.room_memberships, LivePro::RoomMembershipSerializer, root: :memberships
    end

    def create
      guardian.ensure_can_manage_live_pro_room!(@room)
      user = fetch_user
      role = LivePro::RoomMembership.role_value(params[:role])

      if role == LivePro::RoomMembership::ROLE_SPEAKER &&
           ActiveModel::Type::Boolean.new.cast(params[:session_only])
        LivePro::StageRoles.grant_session_speaker!(@room, user)
        return head :no_content
      end

      membership = LivePro::StageRoles.assign_role!(@room, user, role: role)

      # Removing a session grant leaves no membership row behind.
      return head :no_content if membership.new_record?

      render_serialized membership, LivePro::RoomMembershipSerializer, root: :membership
    end

    def update
      guardian.ensure_can_manage_live_pro_room!(@room)
      membership = @room.room_memberships.find(params[:id])
      new_role = params.require(:role)
      role = LivePro::RoomMembership.role_value(new_role)
      LivePro::StageRoles.update_membership!(@room, membership, role: role)

      render_serialized membership, LivePro::RoomMembershipSerializer, root: :membership
    end

    def destroy
      guardian.ensure_can_manage_live_pro_room!(@room)
      membership = @room.room_memberships.find(params[:id])
      LivePro::StageRoles.remove_membership!(@room, membership)

      head :no_content
    end

    private

    def fetch_user
      if params[:user_id]
        User.find(params[:user_id])
      elsif params[:username]
        # Resolving an email would reveal which account owns it to
        # non-staff room managers.
        User.find_by_username(params[:username]) || raise(Discourse::NotFound)
      else
        raise Discourse::InvalidParameters
      end
    end

    def load_room
      @room = LivePro::Room.find(params[:room_id])
    end
  end
end
