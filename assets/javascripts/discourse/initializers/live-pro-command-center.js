import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import LiveCreateRoomModal from "discourse/plugins/discourse-live-pro/discourse/components/modal/live-pro-create-room";
import roomIcon from "../lib/live-pro/room-icon.js";

function roomSubtitle(room, liveProWebrtc) {
  if (liveProWebrtc?.connectionStateFor?.(room.id) === "connected") {
    return i18n("live_pro.command_center.connected");
  }

  const count = room.active_participants?.length || 0;
  if (count > 0) {
    return i18n("live_pro.room_page.participant_count", { count });
  }

  return room.room_type === "stage"
    ? i18n("live_pro.command_center.stage_subtitle")
    : i18n("live_pro.command_center.room_subtitle");
}

function mapLiveRoomToItem(room, liveProWebrtc, groupLabel) {
  if (!room?.name || !room?.slug) {
    return null;
  }

  const participantKeywords = (room.active_participants || []).flatMap(
    (participant) => [participant?.username, participant?.name]
  );

  return {
    id: `live-pro:room:${room.id}`,
    label: room.name,
    subtitle: roomSubtitle(room, liveProWebrtc),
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
      const liveProWebrtc = owner.lookup("service:live-pro-webrtc");
      const modal = owner.lookup("service:modal");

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
              const item = mapLiveRoomToItem(room, liveProWebrtc, groupLabel);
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
            const item = mapLiveRoomToItem(room, liveProWebrtc, groupLabel);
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
