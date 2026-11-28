import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  deliverBlobDownload,
  MAX_BRIDGED_DOWNLOAD_BYTES,
} from "discourse/lib/download-blob";
import { attachmentDownloadStrategy } from "discourse/lib/download-strategy";
import DButton from "discourse/ui-kit/d-button";
import I18n, { i18n } from "discourse-i18n";
import { safeTransferFilename } from "../../lib/live-pro/file-transfer-ui.js";

const KNOWN_ERRORS = new Set([
  "storage_unavailable",
  "storage_failed",
  "storage_insufficient",
  "storage_budget_exceeded",
  "peer_disconnected",
  "timed_out",
  "invalid_data",
  "channel_unavailable",
  "send_failed",
]);

export default class LiveFileTransfer extends Component {
  @service liveProWebrtc;
  @service liveProRooms;

  @tracked saveError = false;
  @tracked saving = false;

  get filename() {
    return safeTransferFilename(this.args.transfer.name);
  }

  get size() {
    return I18n.toHumanSize(this.args.transfer.size);
  }

  get room() {
    return this.liveProRooms.roomById(this.args.transfer.roomId);
  }

  get roomName() {
    return (
      this.room?.name ||
      i18n("live_pro.file_transfer.room", { id: this.args.transfer.roomId })
    );
  }

  get peer() {
    const transfer = this.args.transfer;
    const participant = this.room?.active_participants?.find(
      (user) => Number(user.id) === Number(transfer.userId)
    );
    const username =
      participant?.username ||
      i18n("live_pro.file_transfer.user", { id: transfer.userId });
    return i18n(`live_pro.file_transfer.${transfer.direction}`, { username });
  }

  get status() {
    return i18n(`live_pro.file_transfer.status.${this.args.transfer.status}`);
  }

  get transferError() {
    const code = this.args.transfer.error;
    return KNOWN_ERRORS.has(code) ? i18n(`live_pro.file_transfer.${code}`) : null;
  }

  // The mobile app's downloader can't stream from disk, so it has a size cap.
  get tooLargeForApp() {
    return (
      this.args.transfer.direction === "incoming" &&
      this.args.transfer.size > MAX_BRIDGED_DOWNLOAD_BYTES &&
      attachmentDownloadStrategy() === "bridge"
    );
  }

  get incomingPending() {
    return (
      this.args.transfer.direction === "incoming" &&
      this.args.transfer.status === "pending"
    );
  }

  get active() {
    return ["pending", "waiting", "initializing", "transferring"].includes(
      this.args.transfer.status
    );
  }

  get canSave() {
    return (
      this.args.transfer.direction === "incoming" &&
      this.args.transfer.status === "completed" &&
      this.args.transfer.hasFile === true
    );
  }

  get progress() {
    return Math.round(
      Math.max(0, Math.min(1, Number(this.args.transfer.progress) || 0)) * 100
    );
  }

  @action
  accept() {
    this.liveProWebrtc.acceptFileTransfer(this.args.transfer.id);
  }

  @action
  reject() {
    this.liveProWebrtc.rejectFileTransfer(this.args.transfer.id);
  }

  @action
  cancel() {
    this.liveProWebrtc.cancelFileTransfer(this.args.transfer.id);
  }

  @action
  dismiss() {
    this.liveProWebrtc.dismissFileTransfer(this.args.transfer.id);
  }

  @action
  async save() {
    this.saveError = false;
    this.saving = true;
    try {
      // Force an attachment download, never embed or navigate to remote content.
      // Discourse owns the temporary object URL and revokes it after download.
      const file = await this.liveProWebrtc.getReceivedFile(this.args.transfer.id);
      // File.slice is a lazy disk-backed view; do not read bytes into RAM.
      await deliverBlobDownload(
        file.slice(0, file.size, "application/octet-stream"),
        { fallbackFilename: this.filename }
      );
    } catch {
      this.saveError = true;
    } finally {
      this.saving = false;
    }
  }

  <template>
    <li class="live-pro-file-transfer" data-transfer-id={{@transfer.id}}>
      <div class="live-pro-file-transfer__peer">{{this.peer}}
        ·
        {{this.roomName}}</div>
      <div class="live-pro-file-transfer__name">{{this.filename}}
        ({{this.size}})</div>
      <div
        class="live-pro-file-transfer__status"
        role="status"
      >{{this.status}}</div>
      {{#if this.active}}
        <progress
          aria-label={{this.filename}}
          max="100"
          value={{this.progress}}
        >{{this.progress}}%</progress>
      {{/if}}
      {{#if this.incomingPending}}
        <p class="live-pro-file-transfer__safety">{{i18n
            "live_pro.file_transfer.safety"
          }}</p>
      {{/if}}
      {{#if this.tooLargeForApp}}
        <p class="live-pro-file-transfer__app-limit">{{i18n
            "live_pro.file_transfer.too_large_for_app"
          }}</p>
      {{/if}}
      <div class="live-pro-file-transfer__actions">
        {{#if this.incomingPending}}
          <DButton
            class="btn-primary live-pro-file-transfer__accept"
            @action={{this.accept}}
            @label="live_pro.file_transfer.accept"
          />
          <DButton
            class="live-pro-file-transfer__reject"
            @action={{this.reject}}
            @label="live_pro.file_transfer.reject"
          />
        {{else if this.active}}
          <DButton
            class="live-pro-file-transfer__cancel"
            @action={{this.cancel}}
            @label="live_pro.file_transfer.cancel"
          />
        {{/if}}
        {{#if this.canSave}}
          <DButton
            class="btn-primary live-pro-file-transfer__save"
            @action={{this.save}}
            @disabled={{this.saving}}
            @label="live_pro.file_transfer.save"
          />
        {{/if}}
        {{#unless this.active}}
          <DButton
            class="live-pro-file-transfer__dismiss"
            @action={{this.dismiss}}
            @disabled={{this.saving}}
            @label="live_pro.file_transfer.dismiss"
          />
        {{/unless}}
      </div>
      {{#if this.transferError}}
        <p
          class="live-pro-file-transfer__error"
          role="alert"
        >{{this.transferError}}</p>
      {{/if}}
      {{#if this.saveError}}
        <p role="alert">{{i18n "live_pro.file_transfer.save_failed"}}</p>
      {{/if}}
    </li>
  </template>
}
