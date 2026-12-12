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
  @tracked activeRemoteScreenAudioStreams = null;
  @tracked remoteStreamsRevision = 0;
  attachCalls = [];
  detachCalls = [];

  @action
  attachStream(stream, element) {
    if (typeof MediaStream !== "undefined" && stream instanceof MediaStream) {
      element.srcObject = stream;
    }
    this.attachCalls.push({ stream, element });
  }

  @action
  detachStream(stream, element) {
    if (element.srcObject === stream) {
      element.srcObject = null;
    }
    this.detachCalls.push({ stream, element });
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

  test("omits localStream audio element, prefers activeRemoteScreenAudioStreams, and detaches removed streams", async function (assert) {
    const localStream = { id: "local-stream" };
    const voiceStream = { id: "voice-stream" };
    const idleScreenAudio = { id: "idle-screen-audio" };
    const activeScreenAudio = new MediaStream();

    this.liveProWebrtc.localStream = localStream;
    this.liveProWebrtc.remoteStreams = [voiceStream];
    this.liveProWebrtc.remoteScreenAudioStreams = [idleScreenAudio];
    this.liveProWebrtc.activeRemoteScreenAudioStreams = [];

    await render(<template><LiveVoiceCanvas /></template>);

    assert
      .dom(".live-pro-voice-canvas audio")
      .exists(
        { count: 1 },
        "renders only remote voice when no active screen audio exists"
      );
    assert.false(
      this.liveProWebrtc.attachCalls.some((call) => call.stream === localStream),
      "never attaches localStream to an audio element"
    );

    this.liveProWebrtc.activeRemoteScreenAudioStreams = [activeScreenAudio];
    await settled();

    const voiceAttachCountBeforeRevision = this.liveProWebrtc.attachCalls.length;
    const detachCountBeforeRevision = this.liveProWebrtc.detachCalls.length;
    this.liveProWebrtc.remoteStreamsRevision++;
    await settled();

    assert.strictEqual(
      this.liveProWebrtc.attachCalls.length,
      voiceAttachCountBeforeRevision + 2,
      "re-runs attachStream when remoteStreamsRevision increments"
    );
    assert.strictEqual(
      this.liveProWebrtc.detachCalls.length,
      detachCountBeforeRevision,
      "does not detach unchanged streams when remoteStreamsRevision increments"
    );

    assert
      .dom(".live-pro-voice-canvas__screen-audio")
      .exists({ count: 1 }, "renders activeRemoteScreenAudioStreams");
    assert.strictEqual(
      this.liveProWebrtc.attachCalls.at(-1).stream,
      activeScreenAudio
    );

    const screenEl = this.liveProWebrtc.attachCalls.at(-1).element;
    this.liveProWebrtc.activeRemoteScreenAudioStreams = [];
    await settled();

    assert.true(
      this.liveProWebrtc.detachCalls.some(
        (call) => call.stream === activeScreenAudio && call.element === screenEl
      ),
      "detaches removed stream before element teardown"
    );
    assert.strictEqual(
      screenEl.srcObject,
      null,
      "clears srcObject when stream is detached"
    );
  });
});
