import { modifier } from "ember-modifier";

// Tie ownership to the rendered surface, including argument changes and hiding,
// rather than the lifetime of the always-mounted call widget component.
export default modifier(function watchRoom(
  element,
  [liveProWebrtc, roomId],
  { disabled = false, keepVideo }
) {
  if (roomId && !disabled) {
    return liveProWebrtc.acquireVideoWatch(roomId, { keepVideo });
  }
});
