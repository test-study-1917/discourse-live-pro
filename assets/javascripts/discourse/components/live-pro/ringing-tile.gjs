import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// A grid tile for someone who is being rung but hasn't picked up: styled
// apart from real participant tiles so nobody mistakes them for present.
const LiveRingingTile = <template>
  <div class="live-pro-video-tile live-pro-ringing-tile" ...attributes>
    <div class="live-pro-ringing-tile__animation">
      {{! Placeholder — a bespoke ringing SVG animation will replace this icon }}
      {{dIcon "phone-volume"}}
    </div>
    <div class="live-pro-video-tile__info">
      <span class="live-pro-video-tile__name">
        {{i18n "live_pro.call.calling" username=@user.username}}
      </span>
    </div>
  </div>
</template>;

export default LiveRingingTile;
