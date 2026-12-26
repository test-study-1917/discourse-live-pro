import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  STT_MODELS,
  sttModelDescription,
  sttModelLabel,
  sttModelLanguages,
} from "../../lib/live-pro/stt-models.js";

export default class LiveCaptionSettingsModal extends Component {
  @service liveProWebrtc;

  get sttModelName() {
    return sttModelLabel(this.liveProWebrtc.sttModel);
  }

  get sttModelLanguages() {
    return sttModelLanguages(this.liveProWebrtc.sttModel);
  }

  get sttModelOptions() {
    return Object.keys(STT_MODELS).map((model) => ({
      id: model,
      name: sttModelLabel(model),
      description: sttModelDescription(model),
      languages: sttModelLanguages(model),
      selected: model === this.liveProWebrtc.sttModel,
    }));
  }

  get loadingLabel() {
    if (!this.liveProWebrtc.subtitlesLoading) {
      return null;
    }
    const percent = this.liveProWebrtc.subtitlesProgress;
    if (percent !== null) {
      return i18n("live_pro.caption_settings.downloading", { percent });
    }
    return i18n("live_pro.caption_settings.loading");
  }

  @action
  async chooseSttModel(model, closeMenu) {
    await closeMenu({ focusTrigger: true });
    this.liveProWebrtc.setSttModel(model);
  }

  <template>
    <DModal
      class="live-pro-caption-settings-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "live_pro.caption_settings.title"}}
    >
      <:body>
        <div class="live-pro-caption-settings">
          <p class="live-pro-caption-settings__description">
            {{i18n "live_pro.caption_settings.description"}}
          </p>

          <div class="live-pro-caption-settings__field">
            <label
              class="live-pro-caption-settings__label"
              id="live-pro-caption-settings-model-label"
            >
              {{i18n "live_pro.caption_settings.model"}}
            </label>
            <DMenu
              aria-labelledby="live-pro-caption-settings-model-label"
              @ariaLabelledBy="live-pro-caption-settings-model-label"
              @constrainHeightToViewport={{true}}
              @identifier="live-pro-stt-model"
              @matchTriggerWidth={{true}}
              @modalForMobile={{true}}
              @placement="bottom-start"
              @triggerClass="btn-default live-pro-caption-settings__model-select"
            >
              <:trigger>
                <span class="live-pro-caption-settings__model-name">
                  {{this.sttModelName}}
                </span>
                {{dIcon "angle-down"}}
              </:trigger>
              <:content as |menu|>
                <DDropdownMenu role="menu" as |dropdown|>
                  {{#each this.sttModelOptions as |model|}}
                    <dropdown.item role="none">
                      <DButton
                        aria-checked={{if model.selected "true" "false"}}
                        class={{dConcatClass
                          "live-pro-stt-model-option --with-description"
                          (if model.selected "--selected")
                        }}
                        data-model={{model.id}}
                        role="menuitemradio"
                        @action={{fn this.chooseSttModel model.id menu.close}}
                      >
                        <span class="live-pro-stt-model-option__header">
                          <span class="live-pro-stt-model-option__name">
                            {{model.name}}
                          </span>
                          {{#if model.selected}}
                            {{dIcon
                              "check"
                              class="live-pro-stt-model-option__check"
                            }}
                          {{/if}}
                        </span>
                        <span class="live-pro-stt-model-option__description">
                          {{model.description}}
                        </span>
                        <span class="live-pro-stt-model-option__languages">
                          {{model.languages}}
                        </span>
                      </DButton>
                    </dropdown.item>
                  {{/each}}
                </DDropdownMenu>
              </:content>
            </DMenu>
            <p class="live-pro-caption-settings__languages">
              {{i18n
                "live_pro.caption_settings.supported_languages"
                languages=this.sttModelLanguages
              }}
            </p>
            <p class="live-pro-caption-settings__hint">
              {{i18n "live_pro.caption_settings.model_hint"}}
            </p>
            {{#if this.loadingLabel}}
              <p class="live-pro-caption-settings__status" role="status">
                {{this.loadingLabel}}
              </p>
            {{/if}}
          </div>
        </div>
      </:body>
    </DModal>
  </template>
}
