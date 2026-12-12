# frozen_string_literal: true

require "rails_helper"

RSpec.describe LivePro::UserStatusManager do
  fab!(:user)
  fab!(:room) { Fabricate(:live_pro_room, public: true) }
  fab!(:private_room) { Fabricate(:live_pro_room, public: false) }

  before do
    SiteSetting.live_pro_enabled = true
    SiteSetting.enable_user_status = true
    SiteSetting.live_pro_auto_status_enabled = true
  end

  describe ".set_live_pro_status" do
    it "leaves agent status unchanged" do
      bot = Fabricate(:user, id: -1400)

      described_class.set_live_pro_status(bot, room)

      expect(bot.reload.user_status).to be_nil
    end

    it "sets the user's status with room name and no expiry" do
      described_class.set_live_pro_status(user, room)

      user.reload
      expect(user.user_status.description).to eq("In #{room.name}")
      expect(user.user_status.emoji).to eq("headphones")
      expect(user.user_status.ends_at).to be_nil
    end

    it "does not republish an unchanged status" do
      described_class.set_live_pro_status(user, room)

      messages = MessageBus.track_publish { described_class.set_live_pro_status(user, room) }

      expect(messages).to be_empty
    end

    it "does not leak the name of a private room" do
      described_class.set_live_pro_status(user, private_room)

      user.reload
      expect(user.user_status.description).to eq("In a live room")
      expect(user.user_status.description).not_to include(private_room.name)
    end

    it "hides the room name when the room is not visible site-wide" do
      ephemeral_room = LivePro::Room.new(name: "Call", public: true, ephemeral: true)

      [
        [false, Group::AUTO_GROUPS[:logged_in_users].to_s, false, room],
        [false, Group::AUTO_GROUPS[:staff].to_s, false, room],
        [false, Group::AUTO_GROUPS[:everyone].to_s, true, room],
        [true, Group::AUTO_GROUPS[:trust_level_2].to_s, false, room],
        [
          false,
          "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}",
          false,
          ephemeral_room,
        ],
      ].each do |login_required, allowed_groups, granular, target_room|
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions = granular
        SiteSetting.login_required = login_required
        SiteSetting.live_pro_allowed_groups = allowed_groups

        described_class.set_live_pro_status(user, target_room)

        expect(user.reload.user_status.description).to eq("In a live room")
        expect(user.user_status.description).not_to include(target_room.name)
      end
    end

    it "shows the public room name on a login_required site when all logged-in users can access Live" do
      SiteSetting.login_required = true

      [Group::AUTO_GROUPS[:logged_in_users], Group::AUTO_GROUPS[:trust_level_0]].each do |group_id|
        SiteSetting.live_pro_allowed_groups = group_id.to_s

        described_class.set_live_pro_status(user, room)

        expect(user.reload.user_status.description).to eq("In #{room.name}")
      end
    end

    it "skips when user already has a non-Live status" do
      user.set_status!("On vacation", "palm_tree")

      described_class.set_live_pro_status(user, room)

      user.reload
      expect(user.user_status.emoji).to eq("palm_tree")
    end

    it "overwrites an existing Live status" do
      described_class.set_live_pro_status(user, private_room)

      described_class.set_live_pro_status(user, room)

      user.reload
      expect(user.user_status.description).to eq("In #{room.name}")
    end

    it "keeps a manually chosen status with the same emoji" do
      user.set_status!("Listening to music", "headphones")

      described_class.set_live_pro_status(user, room)

      expect(user.reload.user_status.description).to eq("Listening to music")
    end

    it "skips when enable_user_status is false" do
      SiteSetting.enable_user_status = false

      described_class.set_live_pro_status(user, room)

      expect(user.user_status).to be_nil
    end

    it "skips when live_pro_auto_status_enabled is false" do
      SiteSetting.live_pro_auto_status_enabled = false

      described_class.set_live_pro_status(user, room)

      expect(user.user_status).to be_nil
    end
  end

  describe ".set_afk_status" do
    it "transitions to AFK status when Live owns the current status" do
      described_class.set_live_pro_status(user, room)
      described_class.set_afk_status(user, room)

      user.reload
      expect(user.user_status.description).to eq("AFK in #{room.name}")
      expect(user.user_status.emoji).to eq("sleeping")
      expect(user.user_status.ends_at).to be_nil
    end

    it "does not leak the name of a private room" do
      described_class.set_live_pro_status(user, private_room)
      described_class.set_afk_status(user, private_room)

      user.reload
      expect(user.user_status.description).to eq("AFK in a live room")
      expect(user.user_status.description).not_to include(private_room.name)
    end

    it "hides the room name in AFK status when the room is not visible site-wide" do
      ephemeral_room = LivePro::Room.new(name: "Call", public: true, ephemeral: true)

      [
        [Group::AUTO_GROUPS[:logged_in_users].to_s, room],
        [
          "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}",
          ephemeral_room,
        ],
      ].each do |allowed_groups, target_room|
        SiteSetting.login_required = false
        SiteSetting.live_pro_allowed_groups = allowed_groups

        described_class.set_live_pro_status(user, target_room)
        described_class.set_afk_status(user, target_room)

        expect(user.reload.user_status.description).to eq("AFK in a live room")
        expect(user.user_status.description).not_to include(target_room.name)
      end
    end

    it "skips when the user has a non-Live status" do
      user.set_status!("On vacation", "palm_tree")

      described_class.set_afk_status(user, room)

      user.reload
      expect(user.user_status.emoji).to eq("palm_tree")
    end

    it "skips when user has no status" do
      described_class.set_afk_status(user, room)

      expect(user.user_status).to be_nil
    end
  end

  describe ".clear_live_pro_status" do
    it "clears status when Live owns it" do
      described_class.set_live_pro_status(user, room)
      described_class.clear_live_pro_status(user)

      user.reload
      expect(user.user_status).to be_nil
    end

    it "clears AFK status" do
      described_class.set_live_pro_status(user, room)
      described_class.set_afk_status(user, room)
      described_class.clear_live_pro_status(user)

      user.reload
      expect(user.user_status).to be_nil
    end

    it "does not clear a non-Live status" do
      user.set_status!("On vacation", "palm_tree")

      described_class.clear_live_pro_status(user)

      user.reload
      expect(user.user_status.emoji).to eq("palm_tree")
    end

    it "does nothing when user has no status" do
      expect { described_class.clear_live_pro_status(user) }.not_to raise_error
    end
  end

  describe ".clear_stale_statuses" do
    fab!(:other_user, :user)

    it "clears Live statuses of users not in the live set" do
      described_class.set_live_pro_status(user, room)
      described_class.set_live_pro_status(other_user, room)
      described_class.set_afk_status(other_user, room)
      freeze_time(1.minute.from_now)

      described_class.clear_stale_statuses([user.id])

      expect(user.reload.user_status).to be_present
      expect(other_user.reload.user_status).to be_nil
    end

    it "clears everything when no one is live" do
      described_class.set_live_pro_status(user, room)
      freeze_time(1.minute.from_now)

      described_class.clear_stale_statuses([])

      expect(user.reload.user_status).to be_nil
    end

    it "leaves a freshly set status for the next sweep" do
      described_class.set_live_pro_status(user, room)

      described_class.clear_stale_statuses([])

      expect(user.reload.user_status).to be_present
    end

    it "does not touch non-Live statuses" do
      user.set_status!("On vacation", "palm_tree")
      freeze_time(1.minute.from_now)

      described_class.clear_stale_statuses([])

      expect(user.reload.user_status.emoji).to eq("palm_tree")
    end

    it "does not clear a manually set status that uses a Live emoji" do
      user.set_status!("Sleeping", "sleeping")
      freeze_time(1.minute.from_now)

      described_class.clear_stale_statuses([])

      expect(user.reload.user_status.emoji).to eq("sleeping")
    end

    it "does not clear a manual status that replaced a Live one" do
      described_class.set_live_pro_status(user, room)
      user.set_status!("Listening to music", "headphones")
      freeze_time(1.minute.from_now)

      described_class.clear_stale_statuses([])

      expect(user.reload.user_status.description).to eq("Listening to music")
    end

    it "skips when enable_user_status is false" do
      described_class.set_live_pro_status(user, room)
      SiteSetting.enable_user_status = false
      freeze_time(1.minute.from_now)

      described_class.clear_stale_statuses([])

      expect(user.reload.user_status).to be_present
    end
  end

  describe ".live_pro_status_active?" do
    it "recognizes the active and AFK statuses it set" do
      described_class.set_live_pro_status(user, room)
      expect(described_class.live_pro_status_active?(user)).to eq(true)

      described_class.set_afk_status(user, room)
      expect(described_class.live_pro_status_active?(user)).to eq(true)
    end

    it "does not claim a manual status with a matching emoji" do
      user.set_status!("In Room", "headphones")

      expect(described_class.live_pro_status_active?(user)).to eq(false)
    end
  end

  describe ".refresh_room_statuses" do
    fab!(:afk_user, :user)
    fab!(:manual_status_user, :user)

    it "refreshes owned active and AFK statuses and leaves unowned statuses alone" do
      described_class.set_live_pro_status(user, room)
      described_class.set_live_pro_status(afk_user, room)
      described_class.set_afk_status(afk_user, room)
      manual_status_user.set_status!("Sleeping", "sleeping")

      LivePro::ParticipantTracker.add(room.id, user.id)
      LivePro::ParticipantTracker.add(room.id, afk_user.id)
      LivePro::ParticipantTracker.add(room.id, manual_status_user.id)

      SiteSetting.live_pro_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      described_class.refresh_room_statuses(room)

      expect(user.reload.user_status.emoji).to eq("headphones")
      expect(user.user_status.description).to eq("In a live room")
      expect(user.user_status.description).not_to include(room.name)

      expect(afk_user.reload.user_status.emoji).to eq("sleeping")
      expect(afk_user.user_status.description).to eq("AFK in a live room")
      expect(afk_user.user_status.description).not_to include(room.name)

      expect(manual_status_user.reload.user_status.emoji).to eq("sleeping")
      expect(manual_status_user.user_status.description).to eq("Sleeping")
    end
  end
end
