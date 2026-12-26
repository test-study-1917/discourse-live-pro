import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import LocalAudioPipeline from "discourse/plugins/discourse-live-pro/discourse/lib/live-pro/local-audio-pipeline";
import LocalVideoManager from "discourse/plugins/discourse-live-pro/discourse/lib/live-pro/local-video-manager";
import {
  activeLiveProAudioProcessors,
  activeLiveProVideoProcessor,
  clearLiveProMediaProcessors,
  registerLiveProAudioProcessor,
  registerLiveProVideoProcessor,
  unregisterLiveProAudioProcessor,
  unregisterLiveProVideoProcessor,
} from "discourse/plugins/discourse-live-pro/discourse/lib/live-pro/media-processors";

function createFakeTrack(id, kind = "video") {
  let stopped = false;
  return {
    id,
    kind,
    enabled: true,
    readyState: "live",
    contentHint: "",
    get stopped() {
      return stopped;
    },
    stop() {
      stopped = true;
      this.readyState = "ended";
    },
    addEventListener() {},
    removeEventListener() {},
    applyConstraints: () => Promise.resolve(),
  };
}

function createFakeStream(id, track) {
  return {
    id,
    getTracks: () => [track],
    getVideoTracks: () => (track.kind === "video" ? [track] : []),
    getAudioTracks: () => (track.kind === "audio" ? [track] : []),
  };
}

function buildVideoManager({ syncSpy } = {}) {
  const peerManager = {
    getRoomPeers: () => new Map(),
  };
  return new LocalVideoManager({
    peerManager,
    getLivekitSession: () => ({
      syncLocalVideo: syncSpy || (() => Promise.resolve()),
    }),
    isMeshRoom: () => false,
    isActiveRoom: () => true,
    isConnectingRoom: () => false,
    getFirstActiveRoomId: () => 1,
    getActiveRoomId: () => 1,
    getRoom: () => ({ id: 1, active_participants: [] }),
    canPublish: () => true,
    getCameraQuality: () => "standard",
    getScreenQuality: () => "standard",
    getScreenContent: () => "text",
    isBlurAllowed: () => false,
    setParticipantVideoState: () => {},
    showError: () => {},
    onScreenShareEnded: () => {},
  });
}

module("Live | Unit | Lib | media-processors", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    clearLiveProMediaProcessors();
    this.originalGetUserMedia = navigator.mediaDevices?.getUserMedia;
  });

  hooks.afterEach(function () {
    clearLiveProMediaProcessors();
    if (navigator.mediaDevices && this.originalGetUserMedia) {
      navigator.mediaDevices.getUserMedia = this.originalGetUserMedia;
    }
  });

  test("video processor registry respects priority, availability, and enabled state", function (assert) {
    let lowEnabled = true;
    let highEnabled = false;

    registerLiveProVideoProcessor({
      id: "low",
      priority: 1,
      isEnabled: () => lowEnabled,
      create: () => ({ setup: async (s) => s, teardown() {} }),
    });

    registerLiveProVideoProcessor({
      id: "high",
      priority: 10,
      isAvailable: () => true,
      isEnabled: () => highEnabled,
      create: () => ({ setup: async (s) => s, teardown() {} }),
    });

    assert.strictEqual(activeLiveProVideoProcessor()?.id, "low");

    highEnabled = true;
    assert.strictEqual(activeLiveProVideoProcessor()?.id, "high");

    unregisterLiveProVideoProcessor("high");
    assert.strictEqual(activeLiveProVideoProcessor()?.id, "low");

    lowEnabled = false;
    assert.strictEqual(activeLiveProVideoProcessor(), null);
  });

  test("audio processor registry returns all active processors in priority order", function (assert) {
    registerLiveProAudioProcessor({
      id: "second",
      priority: 5,
      isEnabled: () => true,
      create: () => ({ setup: (s) => s, teardown() {} }),
    });
    registerLiveProAudioProcessor({
      id: "first",
      priority: 20,
      isEnabled: () => true,
      create: () => ({ setup: (s) => s, teardown() {} }),
    });
    registerLiveProAudioProcessor({
      id: "unavailable",
      priority: 50,
      isAvailable: () => false,
      isEnabled: () => true,
      create: () => ({ setup: (s) => s, teardown() {} }),
    });

    assert.deepEqual(
      activeLiveProAudioProcessors().map((p) => p.id),
      ["first", "second"]
    );

    unregisterLiveProAudioProcessor("first");
    assert.deepEqual(
      activeLiveProAudioProcessors().map((p) => p.id),
      ["second"]
    );
  });

  test("PluginApi exposes registerLiveProVideoProcessor and registerLiveProAudioProcessor", function (assert) {
    withPluginApi((api) => {
      assert.strictEqual(typeof api.registerLiveProVideoProcessor, "function");
      assert.strictEqual(typeof api.registerLiveProAudioProcessor, "function");

      api.registerLiveProVideoProcessor({
        id: "via-api",
        isEnabled: () => true,
        create: () => ({ setup: async (s) => s, teardown() {} }),
      });
    });

    assert.strictEqual(activeLiveProVideoProcessor()?.id, "via-api");
  });

  test("LocalVideoManager reconciles external video processors without stopping raw camera", async function (assert) {
    const rawTrack = createFakeTrack("raw-cam", "video");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const processedTrack = createFakeTrack("fx-cam", "video");
    const processedStream = createFakeStream("fx-stream", processedTrack);

    let fxEnabled = false;
    let teardownCount = 0;
    const syncedTracks = [];

    registerLiveProVideoProcessor({
      id: "test-fx",
      isEnabled: () => fxEnabled,
      create: () => ({
        async setup(input) {
          assert.strictEqual(input, rawStream, "receives raw camera stream");
          return processedStream;
        },
        teardown() {
          teardownCount++;
          processedTrack.stop();
        },
      }),
    });

    const manager = buildVideoManager({
      syncSpy: (track) => {
        syncedTracks.push(track?.id ?? null);
        return Promise.resolve();
      },
    });

    // Simulate active camera with raw stream directly to avoid server ajax in unit test.
    manager.stream = rawStream;
    manager.kind = "camera";

    fxEnabled = true;
    await manager.reconcileEffects();

    assert.strictEqual(manager.stream, processedStream);
    assert.strictEqual(manager.activeProcessorId, "test-fx");
    assert.strictEqual(processedTrack.contentHint, "motion");
    assert.deepEqual(syncedTracks, ["fx-cam"]);
    assert.false(rawTrack.stopped, "raw camera track stays alive");

    fxEnabled = false;
    await manager.reconcileEffects();

    assert.strictEqual(manager.stream, rawStream);
    assert.strictEqual(manager.activeProcessorId, null);
    assert.strictEqual(teardownCount, 1);
    assert.false(rawTrack.stopped, "raw camera track stays alive after unwrap");
    assert.deepEqual(syncedTracks, ["fx-cam", "raw-cam"]);

    manager.destroy();
    assert.true(rawTrack.stopped, "raw camera stopped on destroy");
  });

  test("LocalVideoManager calls onFailure and preserves camera when external processor throws", async function (assert) {
    const rawTrack = createFakeTrack("raw-cam", "video");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    let enabled = true;
    let failureError = null;

    registerLiveProVideoProcessor({
      id: "broken-fx",
      isEnabled: () => enabled,
      create: () => ({
        async setup() {
          throw new Error("boom");
        },
        teardown() {},
      }),
      onFailure(error) {
        failureError = error;
        enabled = false;
      },
    });

    const manager = buildVideoManager();
    manager.stream = rawStream;
    manager.kind = "camera";

    await manager.reconcileEffects();

    assert.strictEqual(failureError?.message, "boom");
    assert.strictEqual(manager.stream, rawStream, "keeps raw camera stream");
    assert.strictEqual(manager.activeProcessorId, null);
    manager.destroy();
  });

  test("LocalVideoManager falls back past an external processor that fails without disabling itself", async function (assert) {
    const rawTrack = createFakeTrack("raw-cam", "video");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const fallbackTrack = createFakeTrack("fallback-cam", "video");
    const fallbackStream = createFakeStream("fallback-stream", fallbackTrack);
    let failures = 0;

    registerLiveProVideoProcessor({
      id: "broken-fx",
      priority: 10,
      isEnabled: () => true,
      create: () => ({
        async setup() {
          throw new Error("boom");
        },
        teardown() {},
      }),
      onFailure() {
        failures++;
      },
    });

    registerLiveProVideoProcessor({
      id: "fallback-fx",
      priority: 1,
      isEnabled: () => true,
      create: () => ({
        setup: async () => fallbackStream,
        teardown() {},
      }),
    });

    const manager = buildVideoManager();
    manager.stream = rawStream;
    manager.kind = "camera";

    await manager.reconcileEffects();

    assert.strictEqual(failures, 1);
    assert.strictEqual(manager.activeProcessorId, "fallback-fx");
    assert.strictEqual(manager.stream, fallbackStream);
    manager.destroy();
  });

  test("LocalAudioPipeline wraps mic with post-suppression audio processors and reconciles cleanly", async function (assert) {
    const rawTrack = createFakeTrack("raw-mic", "audio");
    const rawStream = createFakeStream("raw-mic-stream", rawTrack);
    const mixedTrack = createFakeTrack("mixed-mic", "audio");
    const mixedStream = createFakeStream("mixed-mic-stream", mixedTrack);

    navigator.mediaDevices.getUserMedia = async () => rawStream;

    let enabled = false;
    let teardownCount = 0;
    let peerReplaceCount = 0;

    registerLiveProAudioProcessor({
      id: "sfx-mixer",
      isEnabled: () => enabled,
      create: () => ({
        async setup(upstream) {
          assert.strictEqual(upstream, rawStream);
          return mixedStream;
        },
        teardown() {
          teardownCount++;
        },
      }),
    });

    const pipeline = new LocalAudioPipeline({
      onStreamChanged() {},
      onSuppressionFailed() {},
      replaceTrackOnPeers: async () => {
        peerReplaceCount++;
      },
    });

    pipeline.noiseSuppressionMode = "none";
    await pipeline.acquireMicrophone();
    assert.strictEqual(pipeline.stream, rawStream);

    enabled = true;
    await pipeline.reconcileAudioProcessors();
    assert.strictEqual(pipeline.stream, mixedStream);
    assert.strictEqual(peerReplaceCount, 1);

    enabled = false;
    await pipeline.reconcileAudioProcessors();
    assert.strictEqual(pipeline.stream, rawStream);
    assert.strictEqual(teardownCount, 1);
    assert.strictEqual(peerReplaceCount, 2);

    pipeline.stop();
  });

  test("LocalAudioPipeline re-enables a muted input once a processor wraps it", async function (assert) {
    const rawTrack = createFakeTrack("raw-mic", "audio");
    const rawStream = createFakeStream("raw-mic-stream", rawTrack);
    const mixedTrack = createFakeTrack("mixed-mic", "audio");
    const mixedStream = createFakeStream("mixed-mic-stream", mixedTrack);

    navigator.mediaDevices.getUserMedia = async () => rawStream;

    let enabled = false;
    registerLiveProAudioProcessor({
      id: "sfx-mixer",
      isEnabled: () => enabled,
      create: () => ({ setup: async () => mixedStream, teardown() {} }),
    });

    const pipeline = new LocalAudioPipeline({
      onStreamChanged() {},
      onSuppressionFailed() {},
      replaceTrackOnPeers: async () => {},
    });

    pipeline.noiseSuppressionMode = "none";
    await pipeline.acquireMicrophone();
    assert.strictEqual(pipeline.stream, rawStream);

    // Muting disables the published track, which is the raw mic here.
    rawTrack.enabled = false;

    enabled = true;
    await pipeline.reconcileAudioProcessors();
    assert.strictEqual(pipeline.stream, mixedStream);

    pipeline.enableInputTracks();
    assert.true(rawTrack.enabled, "the wrapped mic is audible after unmute");

    pipeline.stop();
  });
});
