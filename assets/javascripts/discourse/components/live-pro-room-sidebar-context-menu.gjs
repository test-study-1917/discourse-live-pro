import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import { i18n } from "discourse-i18n";
import LiveInviteAgentButton from "./live-pro-invite-agent-button.gjs";
import LiveInviteUsersModal from "./modal/live-pro-invite-users.gjs";
import LiveRoomInfoModal from "./modal/live-pro-room-info.gjs";

export default class LiveRoomSidebarContextMenu extends Component {
  @service modal;
  @service liveProWebrtc;
  @service router;
  @service toasts;

  get room() {
    return this.args.data.room;
  }

  get isConnected() {
    return this.liveProWebrtc.connectionStateFor(this.room.id) === "connected";
  }

  get onRoomPage() {
    const currentRoute = this.router.currentRoute;
    return (
      currentRoute?.name === "live-pro-room" &&
      currentRoute?.params?.slug === this.room.slug
    );
  }

  get showWidgetToggle() {
    return this.isConnected && !this.onRoomPage;
  }

  @action
  openRoomPage() {
    this.router.transitionTo("live-pro-room", this.room.slug);
    this.args.close();
  }

  @action
  async openRoomInfo() {
    await this.args.close();
    this.modal.show(LiveRoomInfoModal, { model: { room: this.room } });
  }

  @action
  async openInviteModal() {
    await this.args.close();
    this.modal.show(LiveInviteUsersModal, { model: { room: this.room } });
  }

  @action
  copyRoomLink() {
    const url = this.router.urlFor("live-pro-room", this.room.slug);
    clipboardCopy(new URL(url, window.location.origin).href);
    this.toasts.success({
      duration: "short",
      data: { message: i18n("live_pro.room.link_copied") },
    });
    this.args.close();
  }

  @action
  async editRoom() {
    await this.args.close();
    this.modal.show(LiveRoomInfoModal, {
      model: { room: this.room, isEditing: true },
    });
  }

  @action
  toggleCallWidget() {
    this.liveProWebrtc.toggleCallWidgetHidden();
    this.args.close();
  }

  @action
  leaveRoom() {
    this.liveProWebrtc.leave(this.room);
    this.args.close();
  }

  <template>
    <DDropdownMenu class="live-pro-room-sidebar-context-menu" as |dropdown|>
      <LiveInviteAgentButton
        @closeMenu={{@close}}
        @item={{dropdown.item}}
        @room={{this.room}}
      />
      {{#unless this.onRoomPage}}
        <dropdown.item>
          <DButton
            class="live-pro-room-sidebar-context-menu__open-page"
            @action={{this.openRoomPage}}
            @icon="discourse-expand"
            @label="live_pro.room.open_page"
            @title="live_pro.room.open_page"
          />
        </dropdown.item>
      {{/unless}}
      <dropdown.item>
        <DButton
          class="live-pro-room-sidebar-context-menu__room-info"
          @action={{this.openRoomInfo}}
          @icon="circle-info"
          @label="live_pro.room.info"
          @title="live_pro.room.info"
        />
      </dropdown.item>
      {{#if this.room.can_invite}}
        <dropdown.item>
          <DButton
            class="live-pro-room-sidebar-context-menu__invite"
            @action={{this.openInviteModal}}
            @icon="user-plus"
            @label="live_pro.invite.menu"
            @title="live_pro.invite.menu"
          />
        </dropdown.item>
      {{/if}}
      <dropdown.item>
        <DButton
          class="live-pro-room-sidebar-context-menu__copy-link"
          @action={{this.copyRoomLink}}
          @icon="link"
          @label="live_pro.room.copy_link"
          @title="live_pro.room.copy_link"
        />
      </dropdown.item>
      {{#if this.room.can_manage}}
        <dropdown.item>
          <DButton
            class="live-pro-room-sidebar-context-menu__edit-room"
            @action={{this.editRoom}}
            @icon="pencil"
            @label="live_pro.room.edit"
            @title="live_pro.room.edit"
          />
        </dropdown.item>
      {{/if}}
      {{#if this.showWidgetToggle}}
        <dropdown.item>
          <DButton
            class="live-pro-room-sidebar-context-menu__toggle-widget"
            @action={{this.toggleCallWidget}}
            @icon={{if this.liveProWebrtc.callWidgetHidden "eye" "eye-slash"}}
            @label={{if
              this.liveProWebrtc.callWidgetHidden
              "live_pro.widget.show"
              "live_pro.widget.hide"
            }}
            @title={{if
              this.liveProWebrtc.callWidgetHidden
              "live_pro.widget.show"
              "live_pro.widget.hide"
            }}
          />
        </dropdown.item>
      {{/if}}
      {{#if this.isConnected}}
        <dropdown.item>
          <DButton
            class="live-pro-room-sidebar-context-menu__leave-room --danger"
            @action={{this.leaveRoom}}
            @icon="phone-slash"
            @label="live_pro.room.leave"
            @title="live_pro.room.leave"
          />
        </dropdown.item>
      {{/if}}
    </DDropdownMenu>
  </template>
}
