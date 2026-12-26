import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { NOISE_SUPPRESSION_MODES } from "../../lib/live-pro/audio-processing.js";
import deferred from "../../lib/live-pro/deferred.js";
import { rmsToPercent, sampleRms } from "../../lib/live-pro/input-gate.js";
import {
  applyOutputDevice,
  audioConstraints,
  enumerateAudioDevices,
  outputSelectionSupported,
  SYSTEM_DEFAULT_DEVICE_ID,
} from "../../lib/live-pro/media-devices.js";
import { prefetchEngineAssets } from "../../lib/live-pro/noise-suppression.js";
import {
  engineForMode,
  noiseSuppressionModeLabel,
  noiseSuppressionModeOption,
} from "../../lib/live-pro/ns-engines.js";
import SelectLiveDevice from "../live-pro/select-live-pro-device.gjs";

const METER_INTERVAL_MS = 50;

export default class LiveVoiceSettingsModal extends Component {
  @service liveProWebrtc;
  @service siteSettings;

  @tracked inputDevices = [];
  @tracked outputDevices = [];
  @tracked level = 0;
  @tracked micError = false;
  @tracked testingOutput = false;
  @tracked inputWithheld = false;
  @tracked outputWithheld = false;

  /** Settles at the first device listing, so a select asked before it waits instead of reading an empty list. */
  #firstListing = deferred();

  #previewStream = null;
  #previewContext = null;
  #meterTimer = null;
  #onDeviceChange = () => this.refreshDevices();
  @tracked _devicesListed = false;

  constructor() {
    super(...arguments);
    this.startPreview();
    // Someone opening voice settings may be about to enable suppression;
    // warming the model bytes makes that toggle near-instant.
    const engine = engineForMode(this.liveProWebrtc.noiseSuppressionMode);
    if (engine) {
      prefetchEngineAssets(engine).catch(() => {});
    }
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
    this.#stopPreview();
  }

  get outputSupported() {
    return outputSelectionSupported();
  }

  get showOutputPrompt() {
    return (
      this.outputSupported &&
      this.outputDevices.length <= 1 &&
      !!navigator.mediaDevices?.selectAudioOutput
    );
  }

  get gateThreshold() {
    return this.liveProWebrtc.gateThreshold;
  }

  get busy() {
    return this.liveProWebrtc.noiseSuppressionState === "starting";
  }

  get noiseSuppressionModeOptions() {
    return NOISE_SUPPRESSION_MODES.map((mode) => ({
      id: mode,
      name: noiseSuppressionModeLabel(mode),
    }));
  }

  get noiseSuppressionModeChoices() {
    return NOISE_SUPPRESSION_MODES.map(noiseSuppressionModeOption);
  }

  get qualityOptions() {
    return this.liveProWebrtc.allowedVoiceQualityTiers().map((tier) => ({
      id: tier,
      name: i18n(`live_pro.quality.${tier}`),
    }));
  }

  get showQuality() {
    return this.qualityOptions.length > 1;
  }

  get gateOpen() {
    return this.gateThreshold === 0 || this.level >= this.gateThreshold;
  }

  get meterFillStyle() {
    return trustHTML(`width: ${Math.round(this.level)}%`);
  }

  get thresholdMarkerStyle() {
    return trustHTML(`left: ${this.gateThreshold}%`);
  }

  get inputDeviceChoices() {
    return this.#listedDevices(() => this.inputDevices);
  }

  get outputDeviceChoices() {
    return this.#listedDevices(() => this.outputDevices);
  }

  async startPreview() {
    this.#stopPreview();
    this.micError = false;

    let stream;
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        audio: audioConstraints(this.liveProWebrtc.inputDeviceId),
      });
    } catch {
      if (!this.isDestroying) {
        this.micError = true;
        this.level = 0;
        await this.refreshDevices();
      }
      return;
    }

    if (this.isDestroying) {
      stream.getTracks().forEach((track) => track.stop());
      return;
    }

    this.#previewStream = stream;

    try {
      const context = new AudioContext();
      if (context.state === "suspended") {
        context.resume().catch(() => {});
      }
      const source = context.createMediaStreamSource(stream);
      const analyser = context.createAnalyser();
      analyser.fftSize = 512;
      source.connect(analyser);
      this.#previewContext = context;

      const dataArray = new Uint8Array(analyser.frequencyBinCount);
      const sample = () => {
        this.level = rmsToPercent(sampleRms(analyser, dataArray));
        this.#meterTimer = setTimeout(sample, METER_INTERVAL_MS);
      };
      sample();
    } catch {
      this.micError = true;
    }

    await this.refreshDevices();
  }

  async refreshDevices() {
    const { inputs, outputs, inputsWithheld, outputsWithheld } =
      await enumerateAudioDevices();
    if (this.isDestroying) {
      return;
    }
    this.inputWithheld = inputsWithheld;
    this.outputWithheld = outputsWithheld;

    const defaultOption = {
      id: SYSTEM_DEFAULT_DEVICE_ID,
      name: i18n("live_pro.devices.system_default"),
    };
    this.inputDevices = [defaultOption, ...inputs];
    this.outputDevices = [defaultOption, ...outputs];
    this._devicesListed = true;
    this.#firstListing.resolve();
  }

  @action
  async onInputChange(deviceId) {
    await this.liveProWebrtc.setInputDevice(deviceId);
    await this.startPreview();
  }

  @action
  onOutputChange(deviceId) {
    this.liveProWebrtc.setOutputDevice(deviceId);
  }

  @action
  async chooseOutputDevice() {
    try {
      const device = await navigator.mediaDevices.selectAudioOutput();
      this.liveProWebrtc.setOutputDevice(device.deviceId);
      await this.refreshDevices();
    } catch {}
  }

  @action
  onThresholdChange(event) {
    this.liveProWebrtc.setGateThreshold(parseInt(event.target.value, 10));
  }

  @action
  onNoiseSuppressionModeChange(mode) {
    if (this.busy) {
      return;
    }
    // Serialization and state live in the audio pipeline; "starting" flows
    // back through noiseSuppressionState.
    this.liveProWebrtc.setNoiseSuppressionMode(mode);
  }

  @action
  async toggleEchoCancellation() {
    await this.liveProWebrtc.setEchoCancellation(
      !this.liveProWebrtc.echoCancellation
    );
    // Processing changes swap the capture out from under the level meter.
    await this.startPreview();
  }

  @action
  async toggleAutoGainControl() {
    await this.liveProWebrtc.setAutoGainControl(!this.liveProWebrtc.autoGainControl);
    await this.startPreview();
  }

  @action
  async playOutputTest() {
    if (this.testingOutput) {
      return;
    }
    this.testingOutput = true;

    try {
      const context = new AudioContext();
      const destination = context.createMediaStreamDestination();
      const now = context.currentTime;

      [523.25, 659.25].forEach((frequency, index) => {
        const oscillator = context.createOscillator();
        const gain = context.createGain();
        oscillator.frequency.value = frequency;
        const start = now + index * 0.15;
        gain.gain.setValueAtTime(0.2, start);
        gain.gain.exponentialRampToValueAtTime(0.001, start + 0.3);
        oscillator.connect(gain).connect(destination);
        oscillator.start(start);
        oscillator.stop(start + 0.3);
      });

      const element = new Audio();
      element.srcObject = destination.stream;
      applyOutputDevice(element, this.liveProWebrtc.outputDeviceId);
      await element.play();

      setTimeout(() => {
        element.pause();
        element.srcObject = null;
        context.close().catch(() => {});
        if (!this.isDestroying) {
          this.testingOutput = false;
        }
      }, 700);
    } catch {
      this.testingOutput = false;
    }
  }

  /** The devices once listed, or a promise of them until the first listing. */
  #listedDevices(devices) {
    return this._devicesListed
      ? devices()
      : this.#firstListing.promise.then(devices);
  }

  #stopPreview() {
    if (this.#meterTimer) {
      clearTimeout(this.#meterTimer);
      this.#meterTimer = null;
    }

    if (this.#previewContext) {
      try {
        this.#previewContext.close();
      } catch {}
      this.#previewContext = null;
    }

    if (this.#previewStream) {
      this.#previewStream.getTracks().forEach((track) => track.stop());
      this.#previewStream = null;
    }
  }

  <template>
    <DModal
      class="live-pro-voice-settings-modal"
      @closeModal={{@closeModal}}
      @inline={{@inline}}
      @title={{i18n "live_pro.voice_settings.title"}}
    >
      <:body>
        <div class="live-pro-voice-settings">
          <div class="live-pro-voice-settings__field">
            <label
              class="live-pro-voice-settings__label"
              id="live-pro-voice-settings-input-label"
            >
              {{i18n "live_pro.voice_settings.input_device"}}
            </label>
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <SelectLiveDevice
                class="live-pro-voice-settings__input-select"
                @ariaLabelledBy="live-pro-voice-settings-input-label"
                @devices={{this.inputDeviceChoices}}
                @kind="audioinput"
                @onChange={{this.onInputChange}}
                @value={{this.liveProWebrtc.inputDeviceId}}
                @withheld={{this.inputWithheld}}
              />
            {{else}}
              <ComboBox
                class="live-pro-voice-settings__input-select"
                @content={{this.inputDevices}}
                @onChange={{this.onInputChange}}
                @options={{hash none=false}}
                @value={{this.liveProWebrtc.inputDeviceId}}
              />
            {{/if}}
          </div>

          {{#if this.outputSupported}}
            <div class="live-pro-voice-settings__field">
              <label
                class="live-pro-voice-settings__label"
                id="live-pro-voice-settings-output-label"
              >
                {{i18n "live_pro.voice_settings.output_device"}}
              </label>
              <div class="live-pro-voice-settings__output-row">
                {{#if this.showOutputPrompt}}
                  <DButton
                    class="live-pro-voice-settings__choose-output-btn"
                    @action={{this.chooseOutputDevice}}
                    @icon="headphones"
                    @label="live_pro.voice_settings.choose_output"
                  />
                {{else if this.siteSettings.enable_new_select_controls}}
                  {{! TODO (select-kit-replacement-cleanup) }}
                  <SelectLiveDevice
                    class="live-pro-voice-settings__output-select"
                    @ariaLabelledBy="live-pro-voice-settings-output-label"
                    @devices={{this.outputDeviceChoices}}
                    @kind="audiooutput"
                    @onChange={{this.onOutputChange}}
                    @value={{this.liveProWebrtc.outputDeviceId}}
                    @withheld={{this.outputWithheld}}
                  />
                {{else}}
                  <ComboBox
                    class="live-pro-voice-settings__output-select"
                    @content={{this.outputDevices}}
                    @onChange={{this.onOutputChange}}
                    @options={{hash none=false}}
                    @value={{this.liveProWebrtc.outputDeviceId}}
                  />
                {{/if}}
                <DButton
                  class="live-pro-voice-settings__test-output-btn"
                  @action={{this.playOutputTest}}
                  @disabled={{this.testingOutput}}
                  @icon="play"
                  @label="live_pro.voice_settings.test_output"
                />
              </div>
            </div>
          {{/if}}

          <div class="live-pro-voice-settings__field">
            <label class="live-pro-voice-settings__label">
              {{i18n "live_pro.voice_settings.mic_test"}}
            </label>
            {{#if this.micError}}
              <p class="live-pro-voice-settings__mic-error">
                {{i18n "live_pro.voice_settings.mic_error"}}
              </p>
            {{else}}
              <div
                class="live-pro-voice-settings__meter {{if this.gateOpen '--open'}}"
              >
                <span
                  class="live-pro-voice-settings__meter-fill"
                  style={{this.meterFillStyle}}
                ></span>
                {{#if this.gateThreshold}}
                  <span
                    class="live-pro-voice-settings__meter-threshold"
                    style={{this.thresholdMarkerStyle}}
                  ></span>
                {{/if}}
              </div>
              <p class="live-pro-voice-settings__hint">
                {{i18n "live_pro.voice_settings.mic_test_hint"}}
              </p>
            {{/if}}
          </div>

          <div class="live-pro-voice-settings__field">
            <label
              class="live-pro-voice-settings__label"
              for="live-pro-voice-settings-sensitivity"
            >
              {{i18n "live_pro.voice_settings.input_sensitivity"}}
            </label>
            <input
              class="live-pro-voice-settings__sensitivity-slider"
              id="live-pro-voice-settings-sensitivity"
              max="100"
              min="0"
              type="range"
              value={{this.gateThreshold}}
              {{on "input" this.onThresholdChange}}
            />
            <p class="live-pro-voice-settings__hint">
              {{i18n "live_pro.voice_settings.input_sensitivity_hint"}}
            </p>
          </div>

          <div class="live-pro-voice-settings__field">
            <label
              class="live-pro-voice-settings__label"
              id="live-pro-voice-settings-noise-suppression-label"
            >
              {{i18n "live_pro.voice_settings.noise_suppression"}}
            </label>
            {{! TODO (select-kit-replacement-cleanup) }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class="live-pro-voice-settings__noise-suppression-select"
                @ariaLabelledBy="live-pro-voice-settings-noise-suppression-label"
                @clearMode="never"
                @descriptionField="description"
                @disabled={{this.busy}}
                @onChange={{this.onNoiseSuppressionModeChange}}
                @options={{this.noiseSuppressionModeChoices}}
                @value={{this.liveProWebrtc.noiseSuppressionMode}}
                @variant="static"
              />
            {{else}}
              <ComboBox
                class="live-pro-voice-settings__noise-suppression-select"
                @content={{this.noiseSuppressionModeOptions}}
                @onChange={{this.onNoiseSuppressionModeChange}}
                @options={{hash none=false disabled=this.busy}}
                @value={{this.liveProWebrtc.noiseSuppressionMode}}
              />
            {{/if}}
            <p class="live-pro-voice-settings__hint">
              {{i18n "live_pro.voice_settings.noise_suppression_hint"}}
            </p>
          </div>

          <div class="live-pro-voice-settings__field">
            <DToggleSwitch
              class="live-pro-voice-settings__echo-cancellation-toggle"
              @label="live_pro.voice_settings.echo_cancellation"
              @state={{this.liveProWebrtc.echoCancellation}}
              {{on "click" this.toggleEchoCancellation}}
            />
            <p class="live-pro-voice-settings__hint">
              {{i18n "live_pro.voice_settings.echo_cancellation_hint"}}
            </p>
          </div>

          <div class="live-pro-voice-settings__field">
            <DToggleSwitch
              class="live-pro-voice-settings__auto-gain-toggle"
              @label="live_pro.voice_settings.auto_gain_control"
              @state={{this.liveProWebrtc.autoGainControl}}
              {{on "click" this.toggleAutoGainControl}}
            />
            <p class="live-pro-voice-settings__hint">
              {{i18n "live_pro.voice_settings.auto_gain_control_hint"}}
            </p>
          </div>

          {{#if this.showQuality}}
            <div class="live-pro-voice-settings__field">
              <label
                class="live-pro-voice-settings__label"
                id="live-pro-voice-settings-quality-label"
              >
                {{i18n "live_pro.voice_settings.quality"}}
              </label>
              {{! TODO (select-kit-replacement-cleanup) }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <DSelect
                  class="live-pro-voice-settings__quality-select"
                  @ariaLabelledBy="live-pro-voice-settings-quality-label"
                  @clearMode="never"
                  @onChange={{this.liveProWebrtc.setVoiceQuality}}
                  @options={{this.qualityOptions}}
                  @value={{this.liveProWebrtc.voiceQuality}}
                  @variant="static"
                />
              {{else}}
                <ComboBox
                  class="live-pro-voice-settings__quality-select"
                  @content={{this.qualityOptions}}
                  @onChange={{this.liveProWebrtc.setVoiceQuality}}
                  @options={{hash none=false}}
                  @value={{this.liveProWebrtc.voiceQuality}}
                />
              {{/if}}
              <p class="live-pro-voice-settings__hint">
                {{i18n "live_pro.voice_settings.quality_hint"}}
              </p>
            </div>
          {{/if}}
        </div>
      </:body>
    </DModal>
  </template>
}
