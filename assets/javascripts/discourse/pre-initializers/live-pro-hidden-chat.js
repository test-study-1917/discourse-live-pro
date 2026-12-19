import { cached } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";
import { homepageNavigationDestination } from "discourse/lib/homepage-router-overrides";
import { withPluginApi } from "discourse/lib/plugin-api";

async function leaveHiddenChannel(router, route, channel) {
  const params = {};
  for (let segment = route; segment; segment = segment.parent) {
    Object.assign(params, segment.params);
  }

  const { slug } = await ajax(`/live-pro/chat_channels/${channel.id}/room.json`, {
    data: { thread_id: params.threadId, message_id: params.messageId },
  });
  if (slug) {
    return router.replaceWith("live-pro-room", slug, {
      queryParams: { join: false, chat: false, widget: false },
    });
  }
  return router.replaceWith(homepageNavigationDestination());
}

function configureHiddenChat(api) {
  if (!api.container.lookup("service:site").live_pro_hidden_chat_enabled) {
    return;
  }

  // The room still needs find(id) and the shared channel cache for native thread updates.
  api.modifyClass(
    "service:chat-channels-manager",
    (Superclass) =>
      class extends Superclass {
        @cached
        get channels() {
          return super.channels.filter((channel) => !channel.meta?.live_pro_hidden);
        }
      }
  );

  for (const name of ["chat.channel", "chat.channel.info"]) {
    api.modifyClass(
      `route:${name}`,
      (Superclass) =>
        class extends Superclass {
          afterModel(channel, transition) {
            if (channel?.meta?.live_pro_hidden) {
              return leaveHiddenChannel(this.router, transition.to, channel);
            }
            return super.afterModel(...arguments);
          }
        }
    );
  }

  api.modifyClass(
    "service:chat-drawer-router",
    (Superclass) =>
      class extends Superclass {
        async stateFor(route) {
          await super.stateFor(route);
          const channel = this.model?.channel;
          if (channel?.meta?.live_pro_hidden) {
            this.chat.chatStateManager.storeChatURL("/chat");
            this.chat.chatStateManager.didCloseDrawer();
            this.chat.activeChannel = null;
            return leaveHiddenChannel(this.router, route, channel);
          }
        }
      }
  );
}

export default {
  name: "live-pro-hidden-chat",
  after: "inject-discourse-objects",
  initialize() {
    withPluginApi(configureHiddenChat);
  },
};
