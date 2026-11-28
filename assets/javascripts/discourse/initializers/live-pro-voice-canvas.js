import { withPluginApi } from "discourse/lib/plugin-api";
import LiveGlobalCallLayer from "discourse/plugins/discourse-live-pro/discourse/components/live-pro/global-call-layer";

export default {
  name: "live-pro-voice-canvas",

  initialize(owner) {
    withPluginApi((api) => {
      const currentUser = api.getCurrentUser();
      const siteSettings = owner.lookup("service:site-settings");

      if (!currentUser || !siteSettings.live_pro_enabled) {
        return;
      }

      api.renderInOutlet("below-site-header", LiveGlobalCallLayer);
    });
  },
};
