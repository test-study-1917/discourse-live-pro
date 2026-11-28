import LiveCallButton from "../../components/live-pro/call-button.gjs";

const LiveProfileCallButton = <template>
  {{#if @outletArgs.model.live_pro_can_call}}
    <li class="live-pro-call-button">
      <LiveCallButton @user={{@outletArgs.model}} />
    </li>
  {{/if}}
</template>;

export default LiveProfileCallButton;
