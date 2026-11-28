import LiveCallButton from "../../components/live-pro/call-button.gjs";

const LiveCardCallButton = <template>
  {{#if @outletArgs.user.live_pro_can_call}}
    <li class="user-card-below-message-button live-pro-call-button">
      <LiveCallButton @user={{@outletArgs.user}} />
    </li>
  {{/if}}
</template>;

export default LiveCardCallButton;
