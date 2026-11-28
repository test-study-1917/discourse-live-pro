# frozen_string_literal: true

module LivePro
  class ApplicationController < ::ApplicationController
    requires_plugin ::LivePro::PLUGIN_NAME

    before_action :ensure_logged_in
    before_action :ensure_enabled!

    private

    def ensure_enabled!
      raise Discourse::InvalidAccess.new(I18n.t("live_pro.errors.not_enabled")) unless LivePro.enabled?
    end
  end
end
