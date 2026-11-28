import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DAnimatedEmoji from "discourse/ui-kit/d-animated-emoji";

function offsetStyle(reaction) {
  return trustHTML(`--live-pro-reaction-offset: ${reaction.offset}%`);
}

export default class LiveReactionOverlay extends Component {
  @service emojiStore;
  @service liveProReactions;

  constructor() {
    super(...arguments);
    // Reactions learn which emojis are animated from the emoji list; fetching
    // it on joining the call means even the first one can float animated.
    this.emojiStore.loadList().catch(() => {});
  }

  get reactions() {
    return this.liveProReactions.reactionsFor(this.args.room.id);
  }

  <template>
    {{! Purely decorative: screen readers would otherwise announce every
    reaction, which drowns out the call in a busy room. }}
    <div aria-hidden="true" class="live-pro-reactions">
      {{#each this.reactions key="id" as |reaction|}}
        <span
          class="live-pro-reactions__item"
          data-emoji={{reaction.emoji}}
          style={{offsetStyle reaction}}
        >
          <DAnimatedEmoji
            class="live-pro-reactions__emoji"
            @code={{reaction.emoji}}
          />
          <span class="live-pro-reactions__username">{{reaction.username}}</span>
        </span>
      {{/each}}
    </div>
  </template>
}
