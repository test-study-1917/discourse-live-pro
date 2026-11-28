import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  authorizedExtensions,
  authorizesAllExtensions,
} from "discourse/lib/uploads";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";
import { MEBIBYTE } from "../../lib/live-pro/file-transfer-limits.js";
import { FileTransferRateLimitError } from "../../lib/live-pro/file-transfer-manager.js";

export default class LiveSendFileModal extends Component {
  @service currentUser;
  @service liveProWebrtc;
  @service siteSettings;

  @tracked error = null;
  @tracked sending = false;

  get maxSizeMiB() {
    return this.liveProWebrtc.maxFileTransferSize / MEBIBYTE;
  }

  get allowedExtensions() {
    const staff = !!this.currentUser?.staff;
    if (authorizesAllExtensions(staff, this.siteSettings)) {
      return null;
    }
    return authorizedExtensions(staff, this.siteSettings);
  }

  get accept() {
    return this.allowedExtensions?.map((ext) => `.${ext}`).join(",");
  }

  get allowedExtensionsList() {
    return this.allowedExtensions?.join(", ");
  }

  @action
  async chooseFile(event) {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file || this.sending) {
      return;
    }
    this.error = null;
    if (!this.liveProWebrtc.canSendFileType(file.name)) {
      this.error = i18n("live_pro.file_transfer.not_authorized", {
        extensions: this.allowedExtensionsList,
      });
      return;
    }
    if (file.size > this.liveProWebrtc.maxFileTransferSize) {
      this.error = i18n("live_pro.file_transfer.too_large", {
        limit: this.maxSizeMiB,
      });
      return;
    }
    const { room, participant } = this.args.model;
    if (!this.liveProWebrtc.canSendFile(room.id, participant.id)) {
      this.error = i18n("live_pro.file_transfer.send_failed");
      return;
    }
    this.sending = true;
    try {
      await this.liveProWebrtc.sendFile(room.id, participant.id, file);
      this.args.closeModal();
    } catch (error) {
      this.error =
        error instanceof FileTransferRateLimitError
          ? i18n("live_pro.file_transfer.rate_limited")
          : i18n("live_pro.file_transfer.send_failed");
    } finally {
      this.sending = false;
    }
  }

  <template>
    <DModal
      class="live-pro-send-file-modal"
      @closeModal={{@closeModal}}
      @title="live_pro.file_transfer.send"
    >
      <:body>
        <p>{{i18n
            "live_pro.file_transfer.outgoing"
            username=@model.participant.username
          }}</p>
        <p>{{i18n "live_pro.file_transfer.size_limit" limit=this.maxSizeMiB}}</p>
        {{#if this.allowedExtensionsList}}
          <p class="live-pro-send-file-modal__allowed-types">{{i18n
              "live_pro.file_transfer.allowed_types"
              extensions=this.allowedExtensionsList
            }}</p>
        {{/if}}
        <label>
          {{i18n "live_pro.file_transfer.choose"}}
          <input
            accept={{this.accept}}
            disabled={{this.sending}}
            type="file"
            {{on "change" this.chooseFile}}
          />
        </label>
        {{#if this.error}}
          <p class="alert alert-error" role="alert">{{this.error}}</p>
        {{/if}}
      </:body>
    </DModal>
  </template>
}
