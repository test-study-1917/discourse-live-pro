import Component from "@glimmer/component";
import { registerDestructor } from "@ember/destroyable";
import { service } from "@ember/service";
import Modifier from "ember-modifier";

// Class-based so revision-triggered updates call attachStream without tearing
// down an unchanged stream's element binding on every update.
class BindAudioStreamModifier extends Modifier {
  #element = null;
  #liveProWebrtc = null;
  #stream = null;
  #revision = null;

  constructor(owner, args) {
    super(owner, args);
    registerDestructor(this, () => this.#detach());
  }

  modify(element, [liveProWebrtc, stream, revision]) {
    const targetChanged =
      this.#element !== null &&
      (this.#element !== element ||
        this.#liveProWebrtc !== liveProWebrtc ||
        this.#stream !== stream);

    if (targetChanged) {
      this.#detach();
    }

    if (
      this.#element !== null &&
      !targetChanged &&
      this.#revision === revision
    ) {
      return;
    }

    this.#element = element;
    this.#liveProWebrtc = liveProWebrtc;
    this.#stream = stream;
    this.#revision = revision;
    liveProWebrtc.attachStream(stream, element);
  }

  #detach() {
    const element = this.#element;
    const liveProWebrtc = this.#liveProWebrtc;
    const stream = this.#stream;

    this.#element = null;
    this.#liveProWebrtc = null;
    this.#stream = null;
    this.#revision = null;

    if (!element || !stream || !liveProWebrtc) {
      return;
    }

    liveProWebrtc.detachStream(stream, element);
  }
}

export default class LiveVoiceCanvas extends Component {
  @service liveProWebrtc;

  get remoteStreams() {
    return this.liveProWebrtc.remoteStreams;
  }

  get remoteScreenAudioStreams() {
    return (
      this.liveProWebrtc.activeRemoteScreenAudioStreams ??
      this.liveProWebrtc.remoteScreenAudioStreams
    );
  }

  <template>
    <section class="live-pro-voice-canvas">
      {{#each this.remoteStreams key="id" as |stream|}}
        <audio
          autoplay
          class="live-pro-voice-canvas__voice"
          playsinline
          {{BindAudioStreamModifier
            this.liveProWebrtc
            stream
            this.liveProWebrtc.remoteStreamsRevision
          }}
        />
      {{/each}}

      {{#each this.remoteScreenAudioStreams key="id" as |stream|}}
        <audio
          autoplay
          class="live-pro-voice-canvas__screen-audio"
          playsinline
          {{BindAudioStreamModifier
            this.liveProWebrtc
            stream
            this.liveProWebrtc.remoteStreamsRevision
          }}
        />
      {{/each}}
    </section>
  </template>
}
