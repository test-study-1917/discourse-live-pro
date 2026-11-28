import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";

export default class LiveVoiceCanvas extends Component {
  @service liveProWebrtc;

  get localStream() {
    return this.liveProWebrtc.localStream;
  }

  get remoteStreams() {
    return this.liveProWebrtc.remoteStreams;
  }

  get remoteScreenAudioStreams() {
    return this.liveProWebrtc.remoteScreenAudioStreams;
  }

  <template>
    <section class="live-pro-voice-canvas">
      {{#if this.localStream}}
        <audio
          autoplay
          muted
          playsinline
          {{didInsert (fn this.liveProWebrtc.attachStream this.localStream)}}
          {{didUpdate
            (fn this.liveProWebrtc.attachStream this.localStream)
            this.localStream
          }}
        />
      {{/if}}

      {{#each this.remoteStreams key="id" as |stream|}}
        <audio
          autoplay
          playsinline
          {{didInsert (fn this.liveProWebrtc.attachStream stream)}}
          {{didUpdate (fn this.liveProWebrtc.attachStream stream) stream}}
        />
      {{/each}}

      {{#each this.remoteScreenAudioStreams key="id" as |stream|}}
        <audio
          autoplay
          playsinline
          {{didInsert (fn this.liveProWebrtc.attachStream stream)}}
          {{didUpdate (fn this.liveProWebrtc.attachStream stream) stream}}
        />
      {{/each}}
    </section>
  </template>
}
