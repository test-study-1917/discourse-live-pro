import LiveRoomList from "discourse/plugins/discourse-live-pro/admin/components/live-pro-room-list";

export default <template>
  <LiveRoomList
    @onDestroy={{@controller.destroyRoom}}
    @rooms={{@controller.model.content}}
  />
</template>
