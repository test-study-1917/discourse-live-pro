import { withPluginApi } from "discourse/lib/plugin-api";

const PLUGIN_ID = "discourse-live-pro";

export default {
  name: "live-pro-admin-plugin-configuration-nav",

  initialize(container) {
    const currentUser = container.lookup("service:current-user");
    if (!currentUser?.admin) {
      return;
    }

    withPluginApi((api) => {
      api.setAdminPluginIcon(PLUGIN_ID, "microphone-lines");
      if (!container.lookup("service:site-settings").live_pro_enabled) {
        return;
      }

      api.addAdminPluginConfigurationNav(PLUGIN_ID, [
        {
          label: "live_pro.admin.rooms_title",
          route: "adminPlugins.show.live-pro-rooms",
        },
        {
          label: "live_pro.admin.reports_title",
          route: "adminPlugins.show.live-pro-dashboard",
        },
        {
          label: "live_pro.admin.recordings_title",
          route: "adminPlugins.show.live-pro-recordings",
        },
      ]);
    });
  },
};
