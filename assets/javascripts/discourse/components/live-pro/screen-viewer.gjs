import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import DMenu from "discourse/float-kit/components/d-menu";
import hideApplicationSidebar from "discourse/helpers/hide-application-sidebar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { fullscreenElement } from "../../lib/live-pro/fullscreen.js";
import {
  DEFAULT_TILE_ASPECT,
  trackGridSize,
} from "../../lib/live-pro/video-grid-layout.js";

const FIT = { zoom: 100, x: 0, y: 0 };

export default class LiveScreenViewer extends Component {
  @tracked width = 0;
  @tracked height = 0;
  #drag = null;

  get view() {
    return this.args.views.get(this.args.participantId) ?? FIT;
  }

  get focusLabel() {
    return this.args.focused
      ? i18n("live_pro.video.restore_layout")
      : i18n("live_pro.video.focus_share");
  }

  // Preserve the viewed point across layout changes in picture coordinates,
  // excluding the letterbox bars introduced by object-fit: contain.
  get picture() {
    const aspect = this.args.aspect ?? DEFAULT_TILE_ASPECT;
    const width =
      Math.min(this.width, this.height * aspect) * (this.view.zoom / 100);
    return { width, height: width / aspect };
  }

  get offset() {
    const { width, height } = this.picture;
    const limitX = Math.max(0, (width - this.width) / 2);
    const limitY = Math.max(0, (height - this.height) / 2);
    return {
      x: Math.min(limitX, Math.max(-limitX, this.view.x * width)),
      y: Math.min(limitY, Math.max(-limitY, this.view.y * height)),
    };
  }

  get transform() {
    const { x, y } = this.offset;
    return trustHTML(
      `--share-transform: translate(${x}px, ${y}px) scale(${this.view.zoom / 100});`
    );
  }

  @action
  resize(width, height) {
    this.width = width;
    this.height = height;
  }

  @action
  positionMenu(menu) {
    menu.portalOutletOverrideElement = fullscreenElement();
  }

  @action
  changeZoom(delta) {
    const zoom = Math.min(400, Math.max(100, this.view.zoom + delta));
    if (zoom === 100) {
      this.resetZoom();
      return;
    }
    this.args.views.set(this.args.participantId, { ...this.view, zoom });
  }

  @action
  resetZoom() {
    this.args.views.delete(this.args.participantId);
  }

  @action
  startDrag(event) {
    if (this.view.zoom === 100 || !event.isPrimary || event.button !== 0) {
      return;
    }
    event.currentTarget.setPointerCapture(event.pointerId);
    const { x, y } = this.offset;
    this.#drag = {
      id: event.pointerId,
      x: event.clientX - x,
      y: event.clientY - y,
    };
  }

  @action
  drag(event) {
    if (this.#drag?.id !== event.pointerId) {
      return;
    }
    const { width, height } = this.picture;
    this.args.views.set(this.args.participantId, {
      zoom: this.view.zoom,
      x: (event.clientX - this.#drag.x) / width,
      y: (event.clientY - this.#drag.y) / height,
    });
  }

  @action
  endDrag() {
    this.#drag = null;
  }

  <template>
    {{#if @focused}}
      {{hideApplicationSidebar}}
    {{/if}}
    <div class="live-pro-screen-viewer">
      <div
        class="live-pro-screen-viewer__viewport
          {{if (gt this.view.zoom 100) '--zoomed'}}"
        style={{this.transform}}
        {{trackGridSize this.resize}}
        {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
        {{on "pointerdown" this.startDrag}}
        {{on "pointermove" this.drag}}
        {{on "lostpointercapture" this.endDrag}}
      >
        {{yield}}
      </div>
      <div class="live-pro-screen-viewer__tools">
        <button
          aria-label={{this.focusLabel}}
          class="live-pro-video-tile__focus-share
            {{if @focused 'live-pro-screen-viewer__exit'}}"
          title={{this.focusLabel}}
          type="button"
          {{on "click" (fn @onFocusShare @participantId)}}
        >
          {{dIcon (if @focused "table-cells" "display")}}
        </button>
        <DMenu
          @ariaLabel={{i18n "live_pro.video.zoom"}}
          @beforeTrigger={{this.positionMenu}}
          @icon="magnifying-glass"
          @identifier="live-pro-screen-zoom"
          @offset={{8}}
          @placement="bottom-start"
          @title={{i18n "live_pro.video.zoom"}}
          @triggerClass={{if (gt this.view.zoom 100) "--zoomed"}}
        >
          <:content>
            <div class="live-pro-screen-viewer__zoom">
              <button
                aria-label={{i18n "live_pro.video.zoom_out"}}
                class="live-pro-screen-viewer__zoom-out"
                disabled={{eq this.view.zoom 100}}
                title={{i18n "live_pro.video.zoom_out"}}
                type="button"
                {{on "click" (fn this.changeZoom -25)}}
              >
                {{dIcon "minus"}}
              </button>
              <output>{{this.view.zoom}}%</output>
              <button
                aria-label={{i18n "live_pro.video.zoom_in"}}
                class="live-pro-screen-viewer__zoom-in"
                disabled={{eq this.view.zoom 400}}
                title={{i18n "live_pro.video.zoom_in"}}
                type="button"
                {{on "click" (fn this.changeZoom 25)}}
              >
                {{dIcon "plus"}}
              </button>
              <button
                aria-label={{i18n "live_pro.video.reset_zoom"}}
                class="live-pro-screen-viewer__reset"
                disabled={{eq this.view.zoom 100}}
                title={{i18n "live_pro.video.reset_zoom"}}
                type="button"
                {{on "click" this.resetZoom}}
              >
                {{dIcon "arrow-rotate-left"}}
              </button>
            </div>
          </:content>
        </DMenu>
      </div>
    </div>
  </template>
}
