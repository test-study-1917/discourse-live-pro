# frozen_string_literal: true

class LiveProLivekitAgentValidator
  def initialize(opts = {})
  end

  def valid_value?(value)
    return true unless value.to_s == "t" || value == true

    @error_key =
      if !LivePro::Livekit.cloud? || !LivePro::Livekit.configured?
        "live_pro_livekit_agent_requires_cloud"
      elsif User
            .where(username_lower: LivePro::AgentBot::USERNAME)
            .where.not(id: LivePro::AgentBot.user&.id)
            .exists?
        "live_pro_livekit_agent_username_taken"
      end
    @error_key.nil?
  end

  def error_message
    I18n.t("site_settings.errors.#{@error_key}") if @error_key
  end
end
