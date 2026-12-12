import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  isAiMode,
  NOISE_SUPPRESSION_MODES,
} from "../../lib/live-pro/audio-processing.js";
import {
  enumerateAudioDevices,
  enumerateVideoDevices,
  outputSelectionSupported,
  SYSTEM_DEFAULT_DEVICE_ID,
} from "../../lib/live-pro/media-devices.js";
import { prefetchEngineAssets } from "../../lib/live-pro/noise-suppression.js";
import {
  engineForMode,
  noiseSuppressionModeLabel,
} from "../../lib/live-pro/ns-engines.js";
import { queuePosition } from "../../lib/live-pro/speak-queue.js";
import LiveVideoSettingsModal from "../modal/live-pro-video-settings.gjs";
import LiveVoiceSettingsModal from "../modal/live-pro-voice-settings.gjs";
import LiveCallSubmenu from "./call-submenu.gjs";

const AUDIO_MENU = "live-pro-audio-menu";
const VIDEO_MENU = "live-pro-video-menu";
const SUBMENU = "live-pro-call-submenu";

// The audio/video capture controls shared by the room page and the persistent
// call widget: mic and camera "combo" buttons (a toggle plus a caret opening
// device pickers and settings), plus the deafen and screen-share buttons.
//
// Hosts render this inside their own `__controls` footer and append their
// context-specific tail (overflow menu, leave button, etc.) as siblings.
export default class LiveCallControls extends Component {
  @service currentUser;
  @service dialog;
  @service menu;
  @service modal;
  @service liveProWebrtc;
  @service siteSettings;

  @tracked audioInputDevices = [];
  @tracked audioOutputDevices = [];
  @tracked videoInputDevices = [];
  @tracked recordingPending = false;

  #onDeviceChange = () => {
    this.#listAudioDevices();
    this.loadVideoDevices();
  };

  constructor() {
    super(...arguments);
    navigator.mediaDevices?.addEventListener?.(
      "devicechange",
      this.#onDeviceChange
    );
  }

  willDestroy() {
    super.willDestroy(...arguments);
    navigator.mediaDevices?.removeEventListener?.(
      "devicechange",
      this.#onDeviceChange
    );
  }

  get room() {
    return this.args.room;
  }

  get videoAllowed() {
    return this.liveProWebrtc.videoAllowedIn(this.room);
  }

  get screenShareAllowed() {
    return this.liveProWebrtc.screenShareAllowedIn(this.room);
  }

  get cameraActive() {
    return this.liveProWebrtc.localVideoKind === "camera";
  }

  get screenShareActive() {
    return this.liveProWebrtc.localVideoKind === "screen";
  }

  get cameraDisabled() {
    return (
      !this.cameraActive && !this.liveProWebrtc.canPublishCamera(this.room?.id)
    );
  }

  get cameraShortcutEnabled() {
    return (
      this.liveProWebrtc.canToggleCamera &&
      Number(this.liveProWebrtc.activeRoomId) === Number(this.room?.id)
    );
  }

  get screenShareDisabled() {
    return (
      !this.screenShareActive &&
      !this.liveProWebrtc.canPublishScreen(this.room?.id)
    );
  }

  get showScreenShare() {
    return this.screenShareAllowed && this.liveProWebrtc.screenShareSupported;
  }

  get #ownParticipant() {
    return (this.room?.active_participants || []).find(
      (participant) => Number(participant?.id) === this.currentUser?.id
    );
  }

  get isStageListener() {
    if (this.room?.room_type !== "stage") {
      return false;
    }
    const role = this.#ownParticipant?.role;
    return !!this.#ownParticipant && role !== "moderator" && role !== "speaker";
  }

  get canStepDown() {
    return (
      this.room?.room_type === "stage" &&
      this.#ownParticipant?.role === "speaker" &&
      !this.currentUser?.admin &&
      Number(this.room.creator_id) !== Number(this.currentUser?.id)
    );
  }

  get speakRequestsDisabled() {
    return this.room?.speak_requests_enabled === false;
  }

  get raiseHandDisabled() {
    return !this.handRaisedAt && this.speakRequestsDisabled;
  }

  get handRaisedAt() {
    return this.#ownParticipant?.hand_raised_at;
  }

  get handRaisedPosition() {
    if (!this.handRaisedAt) {
      return null;
    }
    return queuePosition(this.room, this.currentUser?.id);
  }

  get raiseHandTitle() {
    if (!this.handRaisedAt) {
      return this.speakRequestsDisabled
        ? i18n("live_pro.stage.requests_paused_hint")
        : i18n("live_pro.stage.raise_hand");
    }

    const position = this.handRaisedPosition;
    const lowerHand = i18n("live_pro.stage.lower_hand");
    return position
      ? `${lowerHand} — ${i18n("live_pro.stage.queue_position", { position })}`
      : lowerHand;
  }

  get noiseSuppressionOn() {
    return this.liveProWebrtc.noiseSuppressionState === "on";
  }

  get noiseSuppressionStarting() {
    return this.liveProWebrtc.noiseSuppressionState === "starting";
  }

  // Standard (native) suppression is the browser default everywhere, so
  // only the AI mode earns an indicator.
  get showNoiseSuppressionBadge() {
    return (
      this.liveProWebrtc.audioEnabled &&
      isAiMode(this.liveProWebrtc.noiseSuppressionMode) &&
      this.liveProWebrtc.noiseSuppressionState !== "off"
    );
  }

  get currentNoiseSuppressionModeName() {
    return noiseSuppressionModeLabel(this.liveProWebrtc.noiseSuppressionMode);
  }

  get cameraTitle() {
    return this.cameraActive
      ? i18n("live_pro.video.camera_off")
      : i18n("live_pro.video.camera_on");
  }

  get screenShareTitle() {
    return this.screenShareActive
      ? i18n("live_pro.video.screen_share_stop")
      : i18n("live_pro.video.screen_share_start");
  }

  get deafenTitle() {
    return this.liveProWebrtc.deafened
      ? i18n("live_pro.room.deafen_off")
      : i18n("live_pro.room.deafen_on");
  }

  get audioOutputSupported() {
    return outputSelectionSupported();
  }

  get canRecord() {
    return (
      this.room?.can_manage &&
      this.siteSettings.live_pro_livekit_recording_enabled &&
      this.liveProWebrtc.isLivekitRoom(this.room?.id)
    );
  }

  get recordingActive() {
    return !!this.room?.recording;
  }

  get recordTitle() {
    return this.recordingActive
      ? i18n("live_pro.room.recording_stop")
      : i18n("live_pro.room.recording_start");
  }

  get currentInputDeviceName() {
    return this.audioInputDevices.find(
      (device) => device.id === this.liveProWebrtc.inputDeviceId
    )?.name;
  }

  get currentOutputDeviceName() {
    return this.audioOutputDevices.find(
      (device) => device.id === this.liveProWebrtc.outputDeviceId
    )?.name;
  }

  get currentVideoDeviceName() {
    return this.videoInputDevices.find(
      (device) => device.id === this.liveProWebrtc.videoInputDeviceId
    )?.name;
  }

  @action
  micTitleFor(shortcutLabel) {
    if (this.liveProWebrtc.pttEnabled) {
      return i18n("live_pro.ptt.controlled_by_ptt");
    }
    const base = this.liveProWebrtc.audioEnabled
      ? i18n("live_pro.room.mic_on")
      : i18n("live_pro.room.mic_off");
    const title = shortcutLabel ? `${base} (${shortcutLabel})` : base;
    if (this.showNoiseSuppressionBadge && this.noiseSuppressionOn) {
      return `${title} — ${i18n("live_pro.room.noise_suppression_active")}`;
    }
    return title;
  }

  @action
  toggleMute() {
    this.liveProWebrtc.toggleMute();
  }

  @action
  toggleDeafen() {
    this.liveProWebrtc.toggleDeafen();
  }

  @action
  cameraTitleFor(shortcutLabel) {
    return shortcutLabel
      ? `${this.cameraTitle} (${shortcutLabel})`
      : this.cameraTitle;
  }

  @action
  toggleCamera() {
    this.liveProWebrtc.toggleCamera();
  }

  @action
  toggleScreenShare() {
    this.liveProWebrtc.toggleScreenShare();
  }

  @action
  async toggleRaiseHand() {
    try {
      await ajax(`/live-pro/rooms/${this.room.id}/request_to_speak`, {
        type: this.handRaisedAt ? "DELETE" : "POST",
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

  @action
  async stepDown() {
    await this.liveProWebrtc.stepDownFromStage(this.room.id);
  }

  @action
  toggleRecording() {
    const stopping = this.recordingActive;

    this.dialog.yesNoConfirm({
      message: stopping
        ? i18n("live_pro.room.recording_stop_confirm")
        : i18n("live_pro.room.recording_confirm"),
      didConfirm: async () => {
        this.recordingPending = true;
        try {
          // The room-wide "recording" broadcast flips the button and shows
          // the indicator; no local state to update here.
          await ajax(`/live-pro/rooms/${this.room.id}/recording`, {
            type: stopping ? "DELETE" : "POST",
          });
        } catch (error) {
          popupAjaxError(error);
        } finally {
          this.recordingPending = false;
        }
      },
    });
  }

  @action
  async openVoiceSettings(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveVoiceSettingsModal);
  }

  @action
  async openVideoSettings(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveVideoSettingsModal);
  }

  @action
  openNoiseSuppressionMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      AUDIO_MENU,
      () =>
        NOISE_SUPPRESSION_MODES.map((mode) => ({
          id: mode,
          label: noiseSuppressionModeLabel(mode),
          selected: mode === this.liveProWebrtc.noiseSuppressionMode,
        })),
      (mode) => this.liveProWebrtc.setNoiseSuppressionMode(mode)
    );
  }

  @action
  async loadAudioDevices() {
    // If the persisted mode is an AI engine, warming its assets makes the
    // next enable (rejoin, unmute) near-instant.
    const engine = engineForMode(this.liveProWebrtc.noiseSuppressionMode);
    if (engine) {
      prefetchEngineAssets(engine).catch(() => {});
    }
    await this.#listAudioDevices();
  }

  @action
  async loadVideoDevices() {
    const inputs = await enumerateVideoDevices();
    if (this.isDestroying) {
      return;
    }
    this.videoInputDevices = [this.#systemDefaultDevice(), ...inputs];
  }

  @action
  openInputDeviceMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      AUDIO_MENU,
      () =>
        this.#deviceItems(
          this.audioInputDevices,
          this.liveProWebrtc.inputDeviceId
        ),
      (id) => this.liveProWebrtc.setInputDevice(id)
    );
  }

  @action
  openOutputDeviceMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      AUDIO_MENU,
      () =>
        this.#deviceItems(
          this.audioOutputDevices,
          this.liveProWebrtc.outputDeviceId
        ),
      (id) => this.liveProWebrtc.setOutputDevice(id)
    );
  }

  @action
  openCameraMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      VIDEO_MENU,
      () =>
        this.#deviceItems(
          this.videoInputDevices,
          this.liveProWebrtc.videoInputDeviceId
        ),
      (id) => this.liveProWebrtc.setVideoInputDevice(id)
    );
  }

  async #listAudioDevices() {
    const { inputs, outputs } = await enumerateAudioDevices();
    if (this.isDestroying) {
      return;
    }
    const defaultDevice = this.#systemDefaultDevice();
    this.audioInputDevices = [defaultDevice, ...inputs];
    this.audioOutputDevices = [defaultDevice, ...outputs];
  }

  #systemDefaultDevice() {
    return {
      id: SYSTEM_DEFAULT_DEVICE_ID,
      name: i18n("live_pro.devices.system_default"),
    };
  }

  // Opened programmatically (not a nested <DMenu>) so the trigger stays a
  // normal full-width menu item, matching core's channel context menu.
  #openSubmenu(event, parentMenu, itemsFor, onSelect) {
    // Anchor to the row button, not the clicked icon/label, so the submenu
    // opens flush to the row's right edge.
    const anchor = event.target.closest(".btn") ?? event.target;
    this.menu.show(anchor, {
      identifier: SUBMENU,
      groupIdentifier: SUBMENU,
      component: LiveCallSubmenu,
      placement: "right-start",
      offset: { mainAxis: 8, crossAxis: -5 },
      modalForMobile: true,
      data: {
        // Read on each render, so an open submenu follows device changes.
        get items() {
          return itemsFor();
        },
        onSelect: (id) => {
          onSelect(id);
          this.menu.close(parentMenu);
        },
      },
    });
  }

  #deviceItems(devices, currentId) {
    return devices.map((device) => ({
      id: device.id,
      label: device.name,
      selected: device.id === currentId,
    }));
  }

  <template>
    {{#unless this.isStageListener}}
      <div class="live-pro-call-controls__combo live-pro-call-controls__mic-combo">
        <DShortcut
          @keys={{unless
            this.liveProWebrtc.pttEnabled
            (if this.siteSettings.live_enabled "mod+alt+d" "mod+d")
          }}
          as |shortcut|
        >
          <DButton
            aria-keyshortcuts={{shortcut.aria}}
            class={{dConcatClass
              "btn-default live-pro-call-controls__combo-main"
              (if this.liveProWebrtc.audioEnabled "" "--off")
            }}
            @action={{this.toggleMute}}
            @disabled={{this.liveProWebrtc.pttEnabled}}
            @icon={{if
              this.liveProWebrtc.audioEnabled
              "microphone"
              "microphone-slash"
            }}
            @translatedTitle={{this.micTitleFor shortcut.label}}
          >
            {{#if this.showNoiseSuppressionBadge}}
              <span
                aria-hidden="true"
                class={{dConcatClass
                  "live-pro-call-controls__ns-badge"
                  (if this.noiseSuppressionStarting "--starting")
                }}
              >
                {{dIcon "discourse-sparkles"}}
              </span>
            {{/if}}
          </DButton>
        </DShortcut>
        <DMenu
          @ariaLabel={{i18n "live_pro.room.audio_options"}}
          @icon="angle-down"
          @identifier="live-pro-audio-menu"
          @onShow={{this.loadAudioDevices}}
          @placement="top-end"
          @title={{i18n "live_pro.room.audio_options"}}
          @triggerClass="btn-default live-pro-call-controls__combo-caret"
        >
          <:content as |audioMenu|>
            <DDropdownMenu as |dropdown|>
              <dropdown.item>
                <DButton
                  class="btn-transparent live-pro-call-menu__device-row"
                  @action={{this.openInputDeviceMenu}}
                  @forwardEvent={{true}}
                  @icon="microphone"
                  @label="live_pro.voice_settings.input_audio"
                  @suffixIcon="angle-right"
                >
                  {{#if this.currentInputDeviceName}}
                    <span class="live-pro-call-menu__current-device">
                      {{this.currentInputDeviceName}}
                    </span>
                  {{/if}}
                </DButton>
              </dropdown.item>
              {{#if this.audioOutputSupported}}
                <dropdown.item>
                  <DButton
                    class="btn-transparent live-pro-call-menu__device-row"
                    @action={{this.openOutputDeviceMenu}}
                    @forwardEvent={{true}}
                    @icon="volume-high"
                    @label="live_pro.voice_settings.output_audio"
                    @suffixIcon="angle-right"
                  >
                    {{#if this.currentOutputDeviceName}}
                      <span class="live-pro-call-menu__current-device">
                        {{this.currentOutputDeviceName}}
                      </span>
                    {{/if}}
                  </DButton>
                </dropdown.item>
              {{/if}}
              <dropdown.divider />
              <dropdown.item>
                <DButton
                  class="btn-transparent live-pro-call-menu__device-row live-pro-call-menu__noise-suppression"
                  @action={{this.openNoiseSuppressionMenu}}
                  @disabled={{this.noiseSuppressionStarting}}
                  @forwardEvent={{true}}
                  @icon="discourse-sparkles"
                  @label="live_pro.voice_settings.noise_suppression"
                  @suffixIcon="angle-right"
                >
                  <span class="live-pro-call-menu__current-device">
                    {{this.currentNoiseSuppressionModeName}}
                  </span>
                </DButton>
              </dropdown.item>
              <dropdown.item>
                <DButton
                  class="btn-transparent"
                  @action={{fn this.openVoiceSettings audioMenu.close}}
                  @icon="sliders"
                  @label="live_pro.voice_settings.audio_settings"
                />
              </dropdown.item>
            </DDropdownMenu>
          </:content>
        </DMenu>
      </div>
    {{/unless}}
    {{#if this.isStageListener}}
      <DMenu
        @ariaLabel={{i18n "live_pro.room.audio_options"}}
        @icon="volume-high"
        @identifier="live-pro-audio-menu"
        @onShow={{this.loadAudioDevices}}
        @placement="top-end"
        @title={{i18n "live_pro.room.audio_options"}}
        @triggerClass="btn-default live-pro-call-controls__listener-audio"
      >
        <:content as |audioMenu|>
          <DDropdownMenu as |dropdown|>
            {{#if this.audioOutputSupported}}
              <dropdown.item>
                <DButton
                  class="btn-transparent live-pro-call-menu__device-row"
                  @action={{this.openOutputDeviceMenu}}
                  @forwardEvent={{true}}
                  @icon="volume-high"
                  @label="live_pro.voice_settings.output_audio"
                  @suffixIcon="angle-right"
                >
                  {{#if this.currentOutputDeviceName}}
                    <span class="live-pro-call-menu__current-device">
                      {{this.currentOutputDeviceName}}
                    </span>
                  {{/if}}
                </DButton>
              </dropdown.item>
            {{/if}}
            <dropdown.item>
              <DButton
                class="btn-transparent"
                @action={{fn this.openVoiceSettings audioMenu.close}}
                @icon="sliders"
                @label="live_pro.voice_settings.audio_settings"
              />
            </dropdown.item>
          </DDropdownMenu>
        </:content>
      </DMenu>
      <DButton
        class={{dConcatClass
          "btn-default live-pro-call-controls__raise-hand"
          (if this.handRaisedAt "--active")
        }}
        @action={{this.toggleRaiseHand}}
        @disabled={{this.raiseHandDisabled}}
        @icon="hand"
        @translatedTitle={{this.raiseHandTitle}}
      >
        {{#if this.handRaisedPosition}}
          <span class="live-pro-call-controls__queue-badge">{{i18n
              "live_pro.stage.queue_position_badge"
              position=this.handRaisedPosition
            }}</span>
        {{/if}}
      </DButton>
    {{/if}}
    {{#if this.canStepDown}}
      <DButton
        class="btn-default live-pro-call-controls__step-down"
        @action={{this.stepDown}}
        @icon="ear-listen"
        @title="live_pro.stage.step_down"
      />
    {{/if}}
    {{! Capture buttons are plain <button>s on purpose: DButton defers its
    action via next(), which lands outside the click event dispatch — Firefox
    only allows getDisplayMedia during the actual dispatch, so a deferred call
    throws NotAllowedError. }}
    {{#if this.videoAllowed}}
      <div class="live-pro-call-controls__combo">
        <DShortcut
          @keys={{if
            this.cameraShortcutEnabled
            (if this.siteSettings.live_enabled "mod+alt+e" "mod+e")
          }}
          as |shortcut|
        >
          <button
            aria-keyshortcuts={{shortcut.aria}}
            aria-label={{this.cameraTitle}}
            class={{dConcatClass
              "btn btn-icon no-text btn-default live-pro-call-controls__combo-main"
              (if this.cameraActive "--active")
            }}
            disabled={{this.cameraDisabled}}
            title={{this.cameraTitleFor shortcut.label}}
            type="button"
            {{on "click" this.toggleCamera}}
          >
            {{dIcon (if this.cameraActive "video" "video-slash")}}
            {{! Zero-width space: matches DButton so an icon-only button keeps
            full button height and aligns with its DButton siblings. }}
            <span aria-hidden="true">&#8203;</span>
          </button>
        </DShortcut>
        <DMenu
          @ariaLabel={{i18n "live_pro.room.video_options"}}
          @icon="angle-down"
          @identifier="live-pro-video-menu"
          @onShow={{this.loadVideoDevices}}
          @placement="top-end"
          @title={{i18n "live_pro.room.video_options"}}
          @triggerClass="btn-default live-pro-call-controls__combo-caret"
        >
          <:content as |videoMenu|>
            <DDropdownMenu as |dropdown|>
              <dropdown.item>
                <DButton
                  class="btn-transparent live-pro-call-menu__device-row"
                  @action={{this.openCameraMenu}}
                  @forwardEvent={{true}}
                  @icon="video"
                  @label="live_pro.video_settings.camera"
                  @suffixIcon="angle-right"
                >
                  {{#if this.currentVideoDeviceName}}
                    <span class="live-pro-call-menu__current-device">
                      {{this.currentVideoDeviceName}}
                    </span>
                  {{/if}}
                </DButton>
              </dropdown.item>
              <dropdown.divider />
              <dropdown.item>
                <DButton
                  class="btn-transparent"
                  @action={{fn this.openVideoSettings videoMenu.close}}
                  @icon="sliders"
                  @label="live_pro.video_settings.title"
                />
              </dropdown.item>
            </DDropdownMenu>
          </:content>
        </DMenu>
      </div>
    {{/if}}
    <DButton
      class={{dConcatClass
        "btn-default"
        (if this.liveProWebrtc.deafened "--off" "")
      }}
      @action={{this.toggleDeafen}}
      @icon={{if this.liveProWebrtc.deafened "volume-xmark" "ear-listen"}}
      @translatedTitle={{this.deafenTitle}}
    />
    {{#if this.canRecord}}
      <DButton
        class={{dConcatClass
          "btn-default live-pro-call-controls__record"
          (if this.recordingActive "--recording")
        }}
        @action={{this.toggleRecording}}
        @disabled={{this.recordingPending}}
        @icon="record-vinyl"
        @translatedTitle={{this.recordTitle}}
      />
    {{/if}}
    {{#if this.showScreenShare}}
      <button
        aria-label={{this.screenShareTitle}}
        class={{dConcatClass
          "btn btn-icon no-text btn-default"
          (if this.screenShareActive "--active")
        }}
        disabled={{this.screenShareDisabled}}
        title={{this.screenShareTitle}}
        type="button"
        {{on "click" this.toggleScreenShare}}
      >
        {{dIcon "display"}}
        <span aria-hidden="true">&#8203;</span>
      </button>
    {{/if}}
  </template>
}
