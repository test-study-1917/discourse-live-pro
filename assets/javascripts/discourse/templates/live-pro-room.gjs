import bodyClass from "discourse/helpers/body-class";
import LiveRoomPage from "discourse/plugins/discourse-live-pro/discourse/components/live-pro/room-page";

export default <template>
  {{bodyClass "has-full-page-chat"}}

  <LiveRoomPage
    @autoJoin={{@controller.join}}
    @dockOnJoin={{@controller.dockOnJoin}}
    @openChat={{@controller.chat}}
    @room={{@model}}
  />
</template>
