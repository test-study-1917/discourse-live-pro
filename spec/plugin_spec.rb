# frozen_string_literal: true

RSpec.describe UserDestroyer do
  describe "live cleanup" do
    fab!(:admin)
    fab!(:user)
    fab!(:other_user, :user)
    fab!(:room) { Fabricate(:live_pro_room, creator: user, public: true) }

    before { SiteSetting.live_pro_enabled = true }

    it "moves the deleted user's rooms to the system user" do
      UserDestroyer.new(admin).destroy(user)

      expect(room.reload.creator_id).to eq(Discourse.system_user.id)
    end

    it "removes memberships and co-presences but keeps sessions as history" do
      session = Fabricate(:live_pro_session, user: user, room: room)
      ids = [user.id, other_user.id].minmax
      co_presence =
        LivePro::CoPresence.create!(
          user_id_1: ids.first,
          user_id_2: ids.last,
          date: Time.zone.today,
          total_seconds: 60,
          session_count: 1,
        )

      UserDestroyer.new(admin).destroy(user)

      expect(LivePro::RoomMembership.where(user_id: user.id)).to be_empty
      expect(LivePro::CoPresence.exists?(co_presence.id)).to eq(false)
      expect(session.reload.user_id).to eq(user.id)
    end
  end
end

RSpec.describe LivePro do
  describe "live status visibility on site setting changes" do
    fab!(:user)
    fab!(:room) { Fabricate(:live_pro_room, public: true) }

    before do
      SiteSetting.live_pro_enabled = true
      SiteSetting.enable_user_status = true
      SiteSetting.live_pro_auto_status_enabled = true
    end

    it "hides room names on active live statuses when live_pro_allowed_groups or login_required tightens" do
      LivePro::ParticipantTracker.add(room.id, user.id)
      LivePro::UserStatusManager.set_live_pro_status(user, room)
      expect(user.reload.user_status.description).to eq("In #{room.name}")

      SiteSetting.live_pro_allowed_groups = Group::AUTO_GROUPS[:staff].to_s

      expect(user.reload.user_status.description).to eq("In a live room")
      expect(user.user_status.description).not_to include(room.name)

      SiteSetting.login_required = true
      SiteSetting.live_pro_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      LivePro::UserStatusManager.set_live_pro_status(user, room)
      expect(user.reload.user_status.description).to eq("In #{room.name}")

      SiteSetting.login_required = false

      expect(user.reload.user_status.description).to eq("In a live room")
      expect(user.user_status.description).not_to include(room.name)
    end

    it "clears Live-owned statuses when enable_user_status is re-enabled without touching manual statuses" do
      manual_user = Fabricate(:user)
      LivePro::UserStatusManager.set_live_pro_status(user, room)
      manual_user.set_status!("Sleeping", "sleeping")
      expect(user.reload.user_status.description).to eq("In #{room.name}")

      SiteSetting.enable_user_status = false
      room.update!(public: false)
      SiteSetting.enable_user_status = true

      expect(user.reload.user_status).to be_nil
      expect(manual_user.reload.user_status.description).to eq("Sleeping")
    end
  end
end
