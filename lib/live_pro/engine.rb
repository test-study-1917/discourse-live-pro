# frozen_string_literal: true

module LivePro
  class Engine < ::Rails::Engine
    isolate_namespace LivePro
    engine_name "live_pro"
  end
end
