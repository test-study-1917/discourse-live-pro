import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import icon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { unlockAudio } from "../../lib/live-pro/sound-effects.js";

export default class LiveCallButton extends Component {
  @service("live-pro-calls") liveProCalls;

  get label() {
    return i18n("live_pro.call.call_user", { username: this.args.user.username });
  }

  // A plain button: the click must synchronously unlock the AudioContext so
  // the waiting tone can play once the call request round-trips, and deferred
  // action wrappers can outlive that activation.
  @action
  async call() {
    unlockAudio();
    try {
      await this.liveProCalls.callUser(this.args.user.username);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <button
      aria-label={{this.label}}
      class="btn btn-default no-text live-pro-call-button__button"
      title={{this.label}}
      type="button"
      {{on "click" this.call}}
    >
      {{icon "phone"}}
      <span aria-hidden="true">&#8203;</span>
    </button>
  </template>
}
