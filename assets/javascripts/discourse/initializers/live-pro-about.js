import { apiInitializer } from "discourse/lib/api";
import { number } from "discourse/lib/formatter";
import { i18n } from "discourse-i18n";

export default apiInitializer((api) => {
  api.addAboutPageActivity("live_pro_users", (periods) => {
    const count = periods["7_days"];
    if (api.container.lookup("service:site-settings").live_pro_enabled && count) {
      return {
        icon: "microphone",
        class: "live-pro-users",
        activityText: i18n("live_pro.about.participants", {
          count,
          formatted_number: number(count),
        }),
        period: i18n("about.activities.periods.last_7_days"),
      };
    }
  });
});
