# frozen_string_literal: true

module LivePro
  class AgentBot
    USERNAME = "live_pro_agent_bot"
    STORE_KEY = "livekit_agent_bot_id"

    def self.user
      id = PluginStore.get(LivePro::PLUGIN_NAME, STORE_KEY).to_i
      User.find_by(id:) if id < -1
    end

    def self.ensure!
      return unless LivePro.enabled?
      return unless SiteSetting.live_pro_livekit_agent_enabled

      DistributedMutex.synchronize("live-pro:agent_bot") do
        user ||
          User.transaction do
            bot =
              User.create!(
                id: BotUser.new(LivePro::PLUGIN_NAME).next_id,
                username: USERNAME,
                name: "Live Pro agent",
                email: "#{SecureRandom.hex(16)}@invalid.invalid",
                active: true,
                approved: true,
                trust_level: TrustLevel[1],
              )
            PluginStore.set(LivePro::PLUGIN_NAME, STORE_KEY, bot.id)
            bot
          end
      end
    end

    def self.available?
      bot = user
      SiteSetting.live_pro_livekit_agent_enabled && Livekit.cloud? && Livekit.configured? &&
        bot&.active? && !bot.suspended?
    end
  end
end
