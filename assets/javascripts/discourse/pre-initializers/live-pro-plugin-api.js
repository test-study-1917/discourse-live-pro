import { withPluginApi } from "discourse/lib/plugin-api";
import {
  clearLiveProMediaProcessors,
  registerLiveProAudioProcessor,
  registerLiveProVideoProcessor,
} from "discourse/plugins/discourse-live-pro/discourse/lib/live-pro/media-processors";

/**
 * Registers a local camera video processor for Discourse Live calls.
 * When active, the highest-priority enabled processor wraps the raw camera
 * MediaStream before publishing to mesh peers or LiveKit (and in the video
 * settings preview), superseding the built-in background blur.
 * `isEnabled` is not observed: call `liveProWebrtc.reconcileVideoEffects()`
 * after its answer changes.
 *
 * @memberof PluginApi
 * @instance
 * @function registerLiveProVideoProcessor
 * @param {Object} processor
 * @param {string} processor.id - unique processor identifier
 * @param {number} [processor.priority=0] - higher wins when multiple are enabled
 * @param {Function} [processor.isAvailable] - returns whether usable in this session
 * @param {Function} processor.isEnabled - returns whether currently enabled
 * @param {Function} processor.create - returns { setup(rawStream): Promise<MediaStream>, teardown() }
 * @param {Function} [processor.onFailure] - called if setup fails
 */

/**
 * Registers a post-suppression local microphone processor for Discourse Live
 * calls. Runs after AI noise suppression and the input gate so injected audio
 * (e.g. sound effects) is not stripped by noise suppression or gated out.
 * `isEnabled` is not observed: call `liveProWebrtc.reconcileAudioProcessors()`
 * after its answer changes.
 *
 * @memberof PluginApi
 * @instance
 * @function registerLiveProAudioProcessor
 * @param {Object} processor
 * @param {string} processor.id - unique processor identifier
 * @param {number} [processor.priority=0] - execution order (higher runs first)
 * @param {Function} [processor.isAvailable] - returns whether usable in this session
 * @param {Function} processor.isEnabled - returns whether currently enabled
 * @param {Function} processor.create - returns { setup(upstream): Promise<MediaStream>|MediaStream, teardown() }
 * @param {Function} [processor.onFailure] - called if setup fails
 */

export default {
  name: "live-pro-plugin-api",
  after: "inject-discourse-objects",

  initialize() {
    withPluginApi((api) => {
      const apiPrototype = Object.getPrototypeOf(api);

      if (!apiPrototype.hasOwnProperty("registerLiveProVideoProcessor")) {
        Object.defineProperty(apiPrototype, "registerLiveProVideoProcessor", {
          value(processor) {
            registerLiveProVideoProcessor(processor);
          },
        });
      }

      if (!apiPrototype.hasOwnProperty("registerLiveProAudioProcessor")) {
        Object.defineProperty(apiPrototype, "registerLiveProAudioProcessor", {
          value(processor) {
            registerLiveProAudioProcessor(processor);
          },
        });
      }
    });
  },

  teardown() {
    clearLiveProMediaProcessors();
  },
};
