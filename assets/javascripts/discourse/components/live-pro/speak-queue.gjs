import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { prioritizeNameInUx } from "discourse/lib/settings";
import DButton from "discourse/ui-kit/d-button";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import { speakQueue } from "../../lib/live-pro/speak-queue.js";

// The ordered request-to-speak queue of a stage room. Everyone sees the
// order; moderators get approve/dismiss controls and a quick requests toggle,
// and a queued viewer can lower their own hand.
export default class LiveSpeakQueue extends Component {
  @service currentUser;
  @service liveProRooms;
  @service liveProWebrtc;

  @tracked togglingRequests = false;

  get room() {
    return this.args.room;
  }

  get canManage() {
    return this.room?.can_manage;
  }

  get speakRequestsEnabled() {
    return this.room?.speak_requests_enabled !== false;
  }

  get entries() {
    return speakQueue(this.room).map((participant, index) => ({
      participant,
      position: index + 1,
      isSelf: Number(participant.id) === this.currentUser?.id,
      name: prioritizeNameInUx(participant.name)
        ? participant.name
        : participant.username,
    }));
  }

  @action
  async toggleSpeakRequests() {
    if (this.togglingRequests) {
      return;
    }

    this.togglingRequests = true;
    try {
      const result = await ajax(`/live-pro/rooms/${this.room.id}`, {
        type: "PUT",
        data: {
          room: {
            speak_requests_enabled: !this.speakRequestsEnabled,
          },
        },
      });
      if (result?.room) {
        this.liveProRooms.handleDirectoryEvent({
          type: "updated",
          room: result.room,
        });
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.togglingRequests = false;
    }
  }

  @action
  async approve(participant) {
    try {
      await ajax(`/live-pro/rooms/${this.room.id}/memberships`, {
        type: "POST",
        data: { user_id: participant.id, role: "speaker", session_only: true },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async dismiss(participant) {
    try {
      await ajax(`/live-pro/rooms/${this.room.id}/request_to_speak`, {
        type: "DELETE",
        data: { user_id: participant.id },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async lowerHand() {
    try {
      await ajax(`/live-pro/rooms/${this.room.id}/request_to_speak`, {
        type: "DELETE",
        data: {
          participant_session_id: this.liveProWebrtc.participantSessionIdFor(
            this.room.id
          ),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <div class="live-pro-speak-queue">
      <div class="live-pro-speak-queue__header">
        <h3 class="live-pro-speak-queue__title">
          {{i18n "live_pro.stage.queue_title"}}
        </h3>
        {{#if this.canManage}}
          <DToggleSwitch
            class="live-pro-speak-queue__toggle-requests"
            disabled={{this.togglingRequests}}
            @label="live_pro.stage.allow_requests_toggle"
            @state={{this.speakRequestsEnabled}}
            {{on "click" this.toggleSpeakRequests}}
          />
        {{/if}}
      </div>
      {{#unless this.speakRequestsEnabled}}
        <div class="live-pro-speak-queue__paused">
          {{i18n "live_pro.stage.requests_paused_hint"}}
        </div>
      {{/unless}}
      {{#if this.entries.length}}
        <ul class="live-pro-speak-queue__list">
          {{#each this.entries key="participant.id" as |entry|}}
            <li
              class={{dConcatClass
                "live-pro-speak-queue__item"
                (if entry.isSelf "--self")
              }}
            >
              <span class="live-pro-speak-queue__position">{{entry.position}}</span>
              {{dAvatar entry.participant imageSize="small"}}
              <span class="live-pro-speak-queue__name">{{entry.name}}</span>
              <span class="live-pro-speak-queue__actions">
                {{#if this.canManage}}
                  <DButton
                    class="btn-transparent live-pro-speak-queue__approve"
                    @action={{fn this.approve entry.participant}}
                    @icon="check"
                    @title="live_pro.stage.approve_request"
                  />
                  <DButton
                    class="btn-transparent live-pro-speak-queue__dismiss"
                    @action={{fn this.dismiss entry.participant}}
                    @icon="xmark"
                    @title="live_pro.stage.dismiss_request"
                  />
                {{else if entry.isSelf}}
                  <DButton
                    class="btn-transparent live-pro-speak-queue__lower"
                    @action={{this.lowerHand}}
                    @icon="xmark"
                    @title="live_pro.stage.lower_hand"
                  />
                {{/if}}
              </span>
            </li>
          {{/each}}
        </ul>
      {{else}}
        <div class="live-pro-speak-queue__empty">
          {{i18n "live_pro.stage.queue_empty"}}
        </div>
      {{/if}}
    </div>
  </template>
}
