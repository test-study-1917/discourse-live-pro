# frozen_string_literal: true

require "rails_helper"

RSpec.describe LivePro do
  describe ".warn" do
    it "disables warning logs by default" do
      expect(SiteSetting.live_pro_verbose_logging).to eq(false)

      logs = track_log_messages { described_class.warn("[live-pro] chat operation failed") }

      expect(logs.warnings).to be_empty
    end

    it "logs warnings only while verbose logging is enabled" do
      logs =
        track_log_messages do
          SiteSetting.live_pro_verbose_logging = true
          described_class.warn("[live-pro] chat operation failed")
          SiteSetting.live_pro_verbose_logging = false
          described_class.warn("[live-pro] chat operation failed")
        end

      expect(logs.warnings).to eq(["[live-pro] chat operation failed"])
    end
  end
end
