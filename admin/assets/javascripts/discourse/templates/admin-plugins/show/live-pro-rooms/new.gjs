import LiveRoomForm from "discourse/plugins/discourse-live-pro/discourse/components/live-pro-room-form";

export default <template>
  <LiveRoomForm @onSave={{@controller.saveRoom}} @room={{@controller.model}} />
</template>
