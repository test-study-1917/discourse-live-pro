import { apiInitializer } from "discourse/lib/api";
import LiveBackToLiveRoomButton from "discourse/plugins/discourse-live-pro/discourse/components/live-pro-back-to-live-pro-room-button";

export default apiInitializer((api) => {
  api.renderInOutlet("chat-thread-navbar-actions", LiveBackToLiveRoomButton);
});
