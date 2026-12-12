import { withPluginApi } from "discourse/lib/plugin-api";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";

function isEditableElement(element) {
  if (!(element instanceof Element)) {
    return false;
  }

  const tag = element.tagName;
  return (
    tag === "INPUT" ||
    tag === "TEXTAREA" ||
    tag === "SELECT" ||
    element.isContentEditable ||
    !!element.closest('[contenteditable="true"]')
  );
}

export default {
  name: "live-pro-keyboard-shortcuts",
  after: "inject-objects",

  initialize() {
    withPluginApi((api) => {
      const currentUser = api.getCurrentUser();
      const siteSettings = api.container.lookup("service:site-settings");

      if (!currentUser || !siteSettings.live_pro_enabled) {
        return;
      }

      const modifier = siteSettings.live_enabled
        ? `${PLATFORM_KEY_MODIFIER}+alt`
        : PLATFORM_KEY_MODIFIER;
      const keys = siteSettings.live_enabled ? ["mod", "alt"] : ["mod"];

      api.addKeyboardShortcut(
        `${modifier}+d`,
        (event) => {
          const liveProWebrtc = api.container.lookup("service:live-pro-webrtc");
          if (!liveProWebrtc?.canToggleMute) {
            return;
          }

          event.preventDefault();
          event.stopPropagation();

          if (event.repeat) {
            return;
          }

          liveProWebrtc.toggleMute();
        },
        {
          global: true,
          help: {
            category: "live_pro",
            name: "live_pro.toggle_mute",
            definition: {
              keys1: [...keys, "d"],
            },
          },
        }
      );

      api.addKeyboardShortcut(
        `${modifier}+e`,
        (event) => {
          event.preventDefault();
          event.stopPropagation();

          if (event.repeat) {
            return;
          }

          api.container.lookup("service:live-pro-webrtc")?.toggleCamera();
        },
        {
          context: (event) => {
            if (
              isEditableElement(event?.target) ||
              isEditableElement(document.activeElement)
            ) {
              return false;
            }

            return !!api.container.lookup("service:live-pro-webrtc")
              ?.canToggleCamera;
          },
          help: {
            category: "live_pro",
            name: "live_pro.toggle_camera",
            definition: {
              keys1: [...keys, "e"],
            },
          },
        }
      );
    });
  },
};
