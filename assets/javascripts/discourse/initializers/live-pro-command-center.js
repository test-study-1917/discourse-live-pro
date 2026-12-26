import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { homepageNavigationDestination } from "discourse/lib/homepage-router-overrides";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import LiveCreateRoomModal from "discourse/plugins/discourse-live-pro/discourse/components/modal/live-pro-create-room";
import roomIcon from "../lib/live-pro/room-icon.js";
import { unlockAudio } from "../lib/live-pro/sound-effects.js";
import { isStageSpeaker } from "../lib/live-pro/stage-roles.js";

const ROOM_PATH_PREFIX = "/live-pro/r/";

function isCallableTarget(entity, currentUser) {
  if (!entity?.username) {
    return false;
  }

  if (entity.id != null && Number(entity.id) <= 0) {
    return false;
  }

  if (
    entity.id != null &&
    currentUser?.id != null &&
    Number(entity.id) === Number(currentUser.id)
  ) {
    return false;
  }

  return entity.username.toLowerCase() !== currentUser?.username?.toLowerCase();
}

function dockRoom(router, routeHistory, liveProWebrtc) {
  liveProWebrtc.setCallWidgetHidden(false);
  const previousURL = routeHistory?.history?.find(
    (url) => !url.startsWith(ROOM_PATH_PREFIX)
  );
  router.replaceWith(previousURL || homepageNavigationDestination());
}

async function toggleRaiseHand(roomId, handRaised, liveProWebrtc) {
  try {
    await ajax(`/live-pro/rooms/${roomId}/request_to_speak`, {
      type: handRaised ? "DELETE" : "POST",
      data: {
        participant_session_id: liveProWebrtc.participantSessionIdFor(roomId),
      },
    });
  } catch (error) {
    popupAjaxError(error);
  }
}

function buildLiveCallActions({
  currentUser,
  shortcutModifier,
  liveProWebrtc,
  routeHistory,
  router,
}) {
  const room = liveProWebrtc?.activeRoom;
  if (!liveProWebrtc?.hasActiveRoom || !room) {
    return [];
  }

  const baseItem = {
    group: "live-pro-call",
    groupLabel: i18n("live_pro.command_center.active_call_group"),
    modes: ["default", "commands"],
    prioritized: true,
  };

  const ownParticipant = (room.active_participants || []).find(
    (participant) => Number(participant?.id) === Number(currentUser.id)
  );
  const isStageRoom = room.room_type === "stage";
  const isStageListener =
    isStageRoom && Boolean(ownParticipant) && !isStageSpeaker(ownParticipant);
  const hasPendingSpeakInvitation =
    isStageListener && Boolean(ownParticipant?.speak_invited_at);
  const handRaised = Boolean(ownParticipant?.hand_raised_at);
  const canToggleRaiseHand =
    isStageListener && (handRaised || room.speak_requests_enabled !== false);
  const canStepDown =
    isStageRoom &&
    ownParticipant?.role === "speaker" &&
    !currentUser.admin &&
    Number(room.creator_id) !== Number(currentUser.id);

  const items = [];

  if (hasPendingSpeakInvitation) {
    items.push(
      {
        ...baseItem,
        id: "live-pro:call:accept-speak-invitation",
        label: i18n("live_pro.stage.join_stage"),
        icon: "microphone",
        keywords: [
          "live",
          "call",
          "stage",
          "speak",
          "accept",
          "invitation",
          "join",
        ],
        perform: () => liveProWebrtc.acceptSpeakInvitation(room.id),
      },
      {
        ...baseItem,
        id: "live-pro:call:decline-speak-invitation",
        label: i18n("live_pro.command_center.decline_stage_invitation"),
        icon: "xmark",
        keywords: ["live", "call", "stage", "speak", "decline", "invitation"],
        perform: () => liveProWebrtc.declineSpeakInvitation(room.id),
      }
    );
  }

  if (liveProWebrtc.canToggleMute) {
    items.push({
      ...baseItem,
      id: "live-pro:call:toggle-mute",
      label: liveProWebrtc.audioEnabled
        ? i18n("live_pro.room.mic_on")
        : i18n("live_pro.room.mic_off"),
      icon: liveProWebrtc.audioEnabled ? "microphone-slash" : "microphone",
      shortcut: `${shortcutModifier}+d`,
      keywords: [
        "live",
        "call",
        "mute",
        "unmute",
        "mic",
        "microphone",
        "audio",
      ],
      perform: () => liveProWebrtc.toggleMute(),
    });
  }

  if (canToggleRaiseHand) {
    items.push({
      ...baseItem,
      id: "live-pro:call:toggle-raise-hand",
      label: handRaised
        ? i18n("live_pro.stage.lower_hand")
        : i18n("live_pro.stage.raise_hand"),
      icon: "hand",
      keywords: [
        "live",
        "call",
        "stage",
        "hand",
        "raise",
        "lower",
        "speak",
        "request",
      ],
      perform: () => toggleRaiseHand(room.id, handRaised, liveProWebrtc),
    });
  }

  const cameraActive = liveProWebrtc.localVideoKind === "camera";
  if (
    liveProWebrtc.videoAllowedIn(room) &&
    (cameraActive || liveProWebrtc.canPublishCamera(room.id))
  ) {
    items.push({
      ...baseItem,
      id: "live-pro:call:toggle-camera",
      label: cameraActive
        ? i18n("live_pro.video.camera_off")
        : i18n("live_pro.video.camera_on"),
      icon: cameraActive ? "video-slash" : "video",
      shortcut: liveProWebrtc.canToggleCamera ? `${shortcutModifier}+e` : undefined,
      keywords: ["live", "call", "camera", "video", "webcam"],
      perform: () => liveProWebrtc.toggleCamera(),
    });
  }

  const screenShareActive = liveProWebrtc.localVideoKind === "screen";
  if (
    liveProWebrtc.screenShareAllowedIn(room) &&
    liveProWebrtc.screenShareSupported &&
    (screenShareActive || liveProWebrtc.canPublishScreen(room.id))
  ) {
    items.push({
      ...baseItem,
      id: "live-pro:call:toggle-screen-share",
      label: screenShareActive
        ? i18n("live_pro.video.screen_share_stop")
        : i18n("live_pro.video.screen_share_start"),
      icon: "display",
      keywords: ["live", "call", "screen", "share", "present", "display"],
      perform: () => liveProWebrtc.toggleScreenShare(),
    });
  }

  items.push({
    ...baseItem,
    id: "live-pro:call:toggle-deafen",
    label: liveProWebrtc.deafened
      ? i18n("live_pro.room.deafen_off")
      : i18n("live_pro.room.deafen_on"),
    icon: liveProWebrtc.deafened ? "ear-listen" : "volume-xmark",
    keywords: ["live", "call", "deafen", "undeafen", "audio", "sound"],
    perform: () => liveProWebrtc.toggleDeafen(),
  });

  if (liveProWebrtc.subtitlesAvailable) {
    const transcribing = liveProWebrtc.isTranscribingRoom(room.id);
    items.push(
      {
        ...baseItem,
        id: "live-pro:call:toggle-captions",
        label: liveProWebrtc.subtitlesEnabled
          ? i18n("live_pro.caption_settings.turn_off")
          : i18n("live_pro.caption_settings.turn_on"),
        icon: liveProWebrtc.subtitlesEnabled
          ? "far-closed-captioning"
          : "closed-captioning",
        keywords: ["live", "call", "captions", "subtitles", "cc"],
        perform: () => liveProWebrtc.toggleSubtitles(),
      },
      {
        ...baseItem,
        id: "live-pro:call:toggle-transcript",
        label: transcribing
          ? i18n("live_pro.transcript.stop")
          : i18n("live_pro.transcript.start"),
        icon: transcribing ? "stop" : "far-file-lines",
        keywords: [
          "live",
          "call",
          "transcript",
          "transcribe",
          "record",
          "notes",
        ],
        perform: () => liveProWebrtc.toggleTranscriptRecording(room.id),
      }
    );
  }

  const currentRoute = router?.currentRoute;
  const onActiveRoomPage =
    currentRoute?.name === "live-pro-room" &&
    currentRoute?.params?.slug === room.slug;

  if (onActiveRoomPage) {
    items.push({
      ...baseItem,
      id: "live-pro:call:picture-in-picture",
      label: i18n("live_pro.room.widget_mode"),
      icon: "picture-in-picture",
      keywords: [
        "live",
        "call",
        "pip",
        "picture",
        "widget",
        "dock",
        "minimize",
      ],
      perform: () => dockRoom(router, routeHistory, liveProWebrtc),
    });
  }

  if (!onActiveRoomPage && room.slug) {
    items.push({
      ...baseItem,
      id: "live-pro:call:open-room",
      label: i18n("live_pro.room.open_page"),
      icon: "discourse-expand",
      keywords: [
        "live",
        "call",
        "room",
        "open",
        "full",
        "view",
        "return",
        "back",
      ],
      perform: () => router.transitionTo("live-pro-room", room.slug),
    });
  }

  items.push({
    ...baseItem,
    id: "live-pro:call:leave",
    label: i18n("live_pro.room.leave"),
    icon: "phone-slash",
    keywords: ["live", "call", "leave", "disconnect", "hang up", "exit", "end"],
    perform: () => liveProWebrtc.leave(room),
  });

  if (canStepDown) {
    items.push({
      ...baseItem,
      id: "live-pro:call:step-down",
      label: i18n("live_pro.stage.step_down"),
      icon: "ear-listen",
      keywords: ["live", "call", "stage", "audience", "listener", "step down"],
      perform: () => liveProWebrtc.stepDownFromStage(room.id),
    });
  }

  return items;
}

function mapLiveRoomToItem(room, groupLabel) {
  if (!room?.name || !room?.slug) {
    return null;
  }

  const participantKeywords = (room.active_participants || []).flatMap(
    (participant) => [participant?.username, participant?.name]
  );

  return {
    id: `live-pro:room:${room.id}`,
    label: room.name,
    icon: roomIcon(room),
    url: getURL(`/live-pro/r/${encodeURIComponent(room.slug)}`),
    group: "live-pro",
    groupLabel,
    modes: ["default"],
    keywords: [
      room.name,
      room.slug,
      room.description_excerpt,
      room.room_type,
      "live",
      "voice",
      "room",
      ...participantKeywords,
    ].filter(Boolean),
  };
}

export default {
  name: "live-pro-command-center",

  initialize(owner) {
    withPluginApi((api) => {
      const currentUser = api.getCurrentUser();
      const siteSettings = owner.lookup("service:site-settings");
      const site = owner.lookup("service:site");

      if (!siteSettings.live_pro_enabled) {
        return;
      }

      if (!currentUser && !site.live_pro_public_access) {
        return;
      }

      const roomsService = owner.lookup("service:live-pro-rooms");
      const modal = owner.lookup("service:modal");

      if (currentUser) {
        const liveProCalls = owner.lookup("service:live-pro-calls");
        const liveProWebrtc = owner.lookup("service:live-pro-webrtc");
        const routeHistory = owner.lookup("service:route-history");
        const router = owner.lookup("service:router");

        api.registerCommandCenterProvider({
          id: "live-pro-call",
          modes: ["default", "commands"],
          priority: 6,

          getItems() {
            return buildLiveCallActions({
              currentUser,
              shortcutModifier: siteSettings.live_enabled ? "mod+alt" : "mod",
              liveProWebrtc,
              routeHistory,
              router,
            });
          },
        });

        api.registerValueTransformer(
          "command-center-entity-actions",
          ({ value, context: transformerContext }) => {
            if (!currentUser.live_pro_can_start_call) {
              return value;
            }

            const { type, entity } = transformerContext || {};
            if (type !== "user" || !isCallableTarget(entity, currentUser)) {
              return value;
            }

            const actions = [...value];
            const adminIndex = actions.findIndex((action) =>
              action.id?.startsWith("user:admin:")
            );
            const insertAt = adminIndex === -1 ? actions.length : adminIndex;

            actions.splice(insertAt, 0, {
              id: `live-pro:call:user:${entity.username}`,
              label: i18n("live_pro.command_center.call_user", {
                username: entity.username,
              }),
              icon: "phone",
              keywords: [
                "live",
                "call",
                "voice",
                entity.username,
                entity.name,
              ].filter(Boolean),
              perform: async () => {
                unlockAudio();
                try {
                  await liveProCalls.callUser(entity.username);
                } catch (error) {
                  popupAjaxError(error);
                }
              },
            });

            return actions;
          }
        );
      }

      api.registerCommandCenterProvider({
        id: "live-pro-rooms",
        modes: ["default", "commands"],
        priority: 8,

        getItems(_query, context) {
          const scope = context?.scope;
          const groupLabel = i18n("live_pro.command_center.group");
          const items = [];

          if (!scope || scope === "default") {
            for (const room of roomsService.rooms || []) {
              const item = mapLiveRoomToItem(room, groupLabel);
              if (item) {
                items.push(item);
              }
            }
          }

          if (currentUser && roomsService.canCreateRoom) {
            items.push({
              id: "live-pro:create-room",
              label: i18n("live_pro.command_center.create_room"),
              icon: "plus",
              group: "live-pro",
              groupLabel,
              modes: ["default", "commands"],
              keywords: ["live", "voice", "room", "create", "new"],
              perform: () => modal.show(LiveCreateRoomModal),
            });
          }

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "live-pro-rooms-async",
        async: true,
        modes: ["default"],
        priority: 25,

        async getItems(query, context, signal) {
          const cleanTerm = (query || "").trim().replace(/^[#@>]\s*/, "");
          if (!cleanTerm) {
            return [];
          }

          if (roomsService.ready && !(roomsService.rooms || []).length) {
            try {
              await roomsService.ready;
            } catch {
              return [];
            }
          }

          if (signal?.aborted) {
            return [];
          }

          const groupLabel = i18n("live_pro.command_center.group");
          const items = [];

          for (const room of roomsService.rooms || []) {
            const item = mapLiveRoomToItem(room, groupLabel);
            if (
              item &&
              (!context?.scoreCommandItem ||
                context.scoreCommandItem(item, cleanTerm))
            ) {
              items.push(item);
            }
          }

          return items;
        },
      });
    });
  },
};
