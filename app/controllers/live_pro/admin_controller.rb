# frozen_string_literal: true

module LivePro
  class AdminController < ::Admin::AdminController
    requires_plugin ::LivePro::PLUGIN_NAME

    def index
    end

    def new
    end

    def edit
    end
  end
end
