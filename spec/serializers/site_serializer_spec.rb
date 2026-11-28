# frozen_string_literal: true

RSpec.describe SiteSerializer do
  fab!(:user)

  before { SiteSetting.live_pro_enabled = true }

  def live_pro_video_available
    described_class.new(Site.new(user.guardian), scope: user.guardian, root: false).as_json[
      :live_pro_video_available
    ]
  end

  describe "#live_pro_file_transfers_available" do
    def available
      described_class.new(Site.new(user.guardian), scope: user.guardian, root: false).as_json[
        :live_pro_file_transfers_available
      ]
    end

    it "is false by default and reflects configuration without exposing group ids" do
      expect(available).to eq(false)
      SiteSetting.live_pro_file_transfer_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      expect(available).to eq(true)
      SiteSetting.live_pro_enabled = false
      expect(available).to be_nil # Plugin fields are omitted when Live is disabled.
    end
  end

  describe "#live_pro_video_available" do
    it "is true when either capability has groups" do
      SiteSetting.live_pro_video_allowed_groups = ""
      SiteSetting.live_pro_screen_share_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]

      expect(live_pro_video_available).to eq(true)
    end

    it "is false when neither capability has groups" do
      SiteSetting.live_pro_video_allowed_groups = ""
      SiteSetting.live_pro_screen_share_allowed_groups = ""

      expect(live_pro_video_available).to eq(false)
    end
  end
end
