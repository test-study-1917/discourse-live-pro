// Registries for external plugins that wrap Discourse Live Pro's local camera or
// microphone pipelines (e.g. virtual backgrounds, camera gesture effects, or
// post-suppression audio SFX mixers).
//
// External plugins register through PluginApi:
//   api.registerLiveProVideoProcessor({ id, priority, isAvailable, isEnabled, create, onFailure })
//   api.registerLiveProAudioProcessor({ id, priority, isAvailable, isEnabled, create, onFailure })

const videoProcessors = [];
const audioProcessors = [];

function register(list, kind, processor) {
  if (!processor?.id) {
    throw new Error(
      `Attempted to register a live ${kind} processor without an id.`
    );
  }
  if (typeof processor.isEnabled !== "function") {
    throw new Error(
      `Live ${kind} processor "${processor.id}" must provide an isEnabled() function.`
    );
  }
  if (typeof processor.create !== "function") {
    throw new Error(
      `Live ${kind} processor "${processor.id}" must provide a create() factory.`
    );
  }

  const normalized = {
    priority: 0,
    ...processor,
  };

  const existingIndex = list.findIndex((entry) => entry.id === normalized.id);
  if (existingIndex >= 0) {
    list.splice(existingIndex, 1, normalized);
    return;
  }
  list.push(normalized);
}

function unregister(list, id) {
  const index = list.findIndex((entry) => entry.id === id);
  if (index >= 0) {
    list.splice(index, 1);
  }
}

function sortedProcessors(list) {
  return [...list].sort((a, b) => (b.priority || 0) - (a.priority || 0));
}

function isProcessorActive(processor) {
  try {
    const available =
      typeof processor.isAvailable === "function"
        ? Boolean(processor.isAvailable())
        : true;
    return available && Boolean(processor.isEnabled());
  } catch {
    return false;
  }
}

export function registerLiveProVideoProcessor(processor) {
  register(videoProcessors, "video", processor);
}

export function unregisterLiveProVideoProcessor(id) {
  unregister(videoProcessors, id);
}

export function getRegisteredLiveProVideoProcessors() {
  return sortedProcessors(videoProcessors);
}

export function activeLiveProVideoProcessors() {
  return getRegisteredLiveProVideoProcessors().filter((processor) =>
    isProcessorActive(processor)
  );
}

export function activeLiveProVideoProcessor() {
  return activeLiveProVideoProcessors()[0] || null;
}

export function registerLiveProAudioProcessor(processor) {
  register(audioProcessors, "audio", processor);
}

export function unregisterLiveProAudioProcessor(id) {
  unregister(audioProcessors, id);
}

export function getRegisteredLiveProAudioProcessors() {
  return sortedProcessors(audioProcessors);
}

export function activeLiveProAudioProcessors() {
  return getRegisteredLiveProAudioProcessors().filter((processor) =>
    isProcessorActive(processor)
  );
}

export function clearLiveProMediaProcessors() {
  videoProcessors.length = 0;
  audioProcessors.length = 0;
}
