import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service from "@ember/service";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import LiveVoiceCanvas from "discourse/plugins/discourse-live-pro/discourse/components/live-pro/voice-canvas";

class LiveWebrtcStub extends Service {
  @tracked localStream = null;
  @tracked remoteStreams = [];
  @tracked remoteScreenAudioStreams = [];
  attachCalls = [];

  @action
  attachStream(stream, element) {
    this.attachCalls.push({ stream, element });
  }
}

module("Integration | Component | live-pro/voice-canvas", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.unregister("service:live-pro-webrtc");
    this.owner.register("service:live-pro-webrtc", LiveWebrtcStub);
    this.liveProWebrtc = this.owner.lookup("service:live-pro-webrtc");
  });

  test("re-attaches a remote stream when the object changes but the id stays the same", async function (assert) {
    const firstStream = { id: "peer-stream" };
    const secondStream = { id: "peer-stream" };

    this.liveProWebrtc.remoteStreams = [firstStream];

    await render(<template><LiveVoiceCanvas /></template>);

    assert.strictEqual(this.liveProWebrtc.attachCalls.length, 1);
    assert.strictEqual(this.liveProWebrtc.attachCalls[0].stream, firstStream);

    const element = this.liveProWebrtc.attachCalls[0].element;

    this.liveProWebrtc.remoteStreams = [secondStream];
    await settled();

    assert.strictEqual(this.liveProWebrtc.attachCalls.length, 2);
    assert.strictEqual(this.liveProWebrtc.attachCalls[1].stream, secondStream);
    assert.strictEqual(this.liveProWebrtc.attachCalls[1].element, element);
  });

  test("renders a dedicated sink for each remote screen audio stream", async function (assert) {
    const voiceStream = { id: "voice-stream" };
    const screenAudioStream = { id: "screen-audio-stream" };

    this.liveProWebrtc.remoteStreams = [voiceStream];

    await render(<template><LiveVoiceCanvas /></template>);

    assert.strictEqual(this.liveProWebrtc.attachCalls.length, 1);

    this.liveProWebrtc.remoteScreenAudioStreams = [screenAudioStream];
    await settled();

    assert.strictEqual(this.liveProWebrtc.attachCalls.length, 2);
    assert.strictEqual(
      this.liveProWebrtc.attachCalls[1].stream,
      screenAudioStream
    );
    assert
      .dom(".live-pro-voice-canvas audio")
      .exists({ count: 2 }, "keeps the live sink alongside the screen sink");
  });
});
