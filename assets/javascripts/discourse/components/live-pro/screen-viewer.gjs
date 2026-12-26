import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import hideApplicationSidebar from "discourse/helpers/hide-application-sidebar";
import DButton from "discourse/ui-kit/d-button";
import {
  DEFAULT_TILE_ASPECT,
  trackGridSize,
} from "../../lib/live-pro/video-grid-layout.js";
import LiveVideoTile from "./video-tile.gjs";

export default class LiveScreenViewer extends Component {
  @tracked zoom = 100;
  @tracked x = 0;
  @tracked y = 0;
  #width = 0;
  #height = 0;
  #aspect = DEFAULT_TILE_ASPECT;
  #drag = null;

  get transform() {
    return trustHTML(
      `--share-transform: translate(${this.x}px, ${this.y}px) scale(${this.zoom / 100});`
    );
  }

  @action
  resize(width, height) {
    this.#width = width;
    this.#height = height;
    this.#pan(this.x, this.y);
  }

  @action
  setAspect(_id, aspect) {
    this.#aspect = aspect ?? DEFAULT_TILE_ASPECT;
    this.#pan(this.x, this.y);
  }

  @action
  changeZoom(delta) {
    const previous = this.zoom;
    this.zoom = Math.min(400, Math.max(100, previous + delta));
    this.#pan((this.x * this.zoom) / previous, (this.y * this.zoom) / previous);
  }

  @action
  resetZoom() {
    this.zoom = 100;
    this.x = 0;
    this.y = 0;
  }

  @action
  startDrag(event) {
    if (this.zoom === 100 || !event.isPrimary || event.button !== 0) {
      return;
    }
    event.currentTarget.setPointerCapture(event.pointerId);
    this.#drag = {
      id: event.pointerId,
      x: event.clientX - this.x,
      y: event.clientY - this.y,
    };
  }

  @action
  drag(event) {
    if (this.#drag?.id === event.pointerId) {
      this.#pan(event.clientX - this.#drag.x, event.clientY - this.#drag.y);
    }
  }

  @action
  endDrag() {
    this.#drag = null;
  }

  // The video uses object-fit: contain. Only the picture, not its letterbox
  // bars, can be dragged past the edge of the viewport.
  #pan(x, y) {
    const scale = this.zoom / 100;
    const width = Math.min(this.#width, this.#height * this.#aspect);
    const height = width / this.#aspect;
    const limitX = Math.max(0, (width * scale - this.#width) / 2);
    const limitY = Math.max(0, (height * scale - this.#height) / 2);
    this.x = Math.min(limitX, Math.max(-limitX, x));
    this.y = Math.min(limitY, Math.max(-limitY, y));
  }

  <template>
    {{hideApplicationSidebar}}
    <div class="live-pro-screen-viewer">
      <div
        class="live-pro-screen-viewer__viewport {{if (gt this.zoom 100) '--zoomed'}}"
        style={{this.transform}}
        {{trackGridSize this.resize}}
        {{! eslint-disable-next-line ember/template-no-pointer-down-event-binding }}
        {{on "pointerdown" this.startDrag}}
        {{on "pointermove" this.drag}}
        {{on "lostpointercapture" this.endDrag}}
      >
        <LiveVideoTile
          @onAspect={{this.setAspect}}
          @participant={{@participant}}
          @room={{@room}}
          @showVideo={{true}}
        />
      </div>
      <div class="live-pro-screen-viewer__tools">
        <DButton
          class="btn-transparent live-pro-screen-viewer__zoom-out"
          @action={{fn this.changeZoom -25}}
          @ariaLabel="live_pro.video.zoom_out"
          @disabled={{eq this.zoom 100}}
          @icon="minus"
          @title="live_pro.video.zoom_out"
        />
        <output>{{this.zoom}}%</output>
        <DButton
          class="btn-transparent live-pro-screen-viewer__zoom-in"
          @action={{fn this.changeZoom 25}}
          @ariaLabel="live_pro.video.zoom_in"
          @disabled={{eq this.zoom 400}}
          @icon="plus"
          @title="live_pro.video.zoom_in"
        />
        <DButton
          class="btn-transparent live-pro-screen-viewer__reset"
          @action={{this.resetZoom}}
          @disabled={{eq this.zoom 100}}
          @label="live_pro.video.reset_zoom"
        />
        <DButton
          class="btn-default live-pro-screen-viewer__exit"
          @action={{@onExit}}
          @label="live_pro.video.restore_layout"
        />
      </div>
    </div>
  </template>
}
