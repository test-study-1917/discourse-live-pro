import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import LiveFileTransfer from "./file-transfer.gjs";

// Rendered globally, independently of the room page, widget and dropdowns.
export default class LiveFileTransfers extends Component {
  @service liveProWebrtc;

  @tracked collapsed = false;
  @tracked collapsedOfferIds = [];

  get pendingOffers() {
    return this.liveProWebrtc.fileTransfers.filter(
      (transfer) =>
        transfer.direction === "incoming" && transfer.status === "pending"
    );
  }

  get hasFinished() {
    return this.liveProWebrtc.fileTransfers.some(
      (transfer) =>
        !["pending", "waiting", "initializing", "transferring"].includes(
          transfer.status
        )
    );
  }

  get expanded() {
    // New offers need attention, but progress updates should not undo the
    // user's choice to collapse offers they have already seen.
    return (
      !this.collapsed ||
      this.pendingOffers.some(
        (transfer) => !this.collapsedOfferIds.includes(transfer.id)
      )
    );
  }

  @action
  toggleExpanded() {
    const collapse = this.expanded;
    this.collapsedOfferIds = this.pendingOffers.map((transfer) => transfer.id);
    this.collapsed = collapse;
  }

  @action
  dismissFinished() {
    this.liveProWebrtc.dismissFinishedFileTransfers();
  }

  <template>
    {{#if this.liveProWebrtc.fileTransfers.length}}
      <section
        aria-label={{i18n "live_pro.file_transfer.title"}}
        class="live-pro-file-transfers"
      >
        <div class="live-pro-file-transfers__header">
          <div>
            <h2>{{i18n "live_pro.file_transfer.title"}}</h2>
            <span class="live-pro-file-transfers__summary" role="status">{{i18n
                "live_pro.file_transfer.pending_count"
                count=this.pendingOffers.length
              }}</span>
          </div>
          {{#if this.hasFinished}}
            <DButton
              class="live-pro-file-transfers__dismiss-finished"
              @action={{this.dismissFinished}}
              @label="live_pro.file_transfer.dismiss_finished"
            />
          {{/if}}
          <DButton
            aria-controls="live-pro-file-transfers-list"
            aria-expanded={{if this.expanded "true" "false"}}
            class="live-pro-file-transfers__toggle"
            @action={{this.toggleExpanded}}
            @label={{if
              this.expanded
              "live_pro.file_transfer.collapse"
              "live_pro.file_transfer.expand"
            }}
          />
        </div>
        <ul hidden={{not this.expanded}} id="live-pro-file-transfers-list">
          {{#each this.liveProWebrtc.fileTransfers key="id" as |transfer|}}
            <LiveFileTransfer @transfer={{transfer}} />
          {{/each}}
        </ul>
      </section>
    {{/if}}
  </template>
}
