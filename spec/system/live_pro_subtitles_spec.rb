# frozen_string_literal: true

require_relative "../support/live_pro_fake_media"

describe "Live subtitles" do
  fab!(:user)
  fab!(:admin)
  fab!(:room) { Fabricate(:live_pro_room, name: "Live Room", creator: admin, public: true) }

  before do
    user.activate
    SiteSetting.live_pro_enabled = true
    SiteSetting.live_pro_mesh_privacy_warning_enabled = false
    SiteSetting.live_pro_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    sign_in(user)
    install_live_pro_fake_media
  end

  def stub_webgpu
    page.driver.with_browser_page { |browser_page| browser_page.add_init_script(script: <<~JS) }
        if (!navigator.gpu) {
          Object.defineProperty(navigator, "gpu", { configurable: true, value: {} });
        }
      JS
  end

  def join_room
    visit("/live-pro/r/#{room.slug}")
    click_button(I18n.t("js.live_pro.room.join"))
    expect(page).to have_css(".live-pro-room-page__leave")
  end

  def open_voice_settings
    find("button[data-identifier='live-pro-audio-menu']").click
    within(".fk-d-menu[data-identifier='live-pro-audio-menu']") do
      click_button(I18n.t("js.live_pro.voice_settings.audio_settings"))
    end
    expect(page).to have_css(".live-pro-voice-settings-modal")
  end

  def open_captions_menu
    find("button[data-identifier='live-pro-captions-menu']").click
    expect(page).to have_css(".fk-d-menu[data-identifier='live-pro-captions-menu']")
  end

  def model_menu
    PageObjects::Components::DMenu.new(
      ".live-pro-caption-settings__model-select",
      "live-pro-stt-model",
    )
  end

  it "hides the captions button when the site setting is off" do
    SiteSetting.live_pro_subtitles_enabled = false
    stub_webgpu
    join_room

    expect(page).to have_no_css(".live-pro-call-controls__captions-combo")

    open_voice_settings
    within(".live-pro-voice-settings") do
      expect(page).to have_no_content(I18n.t("js.live_pro.caption_settings.model"))
    end
  end

  it "toggles captions from the call bar, exposes transcript recording under captions, and saves the caption model in caption settings" do
    SiteSetting.live_pro_subtitles_enabled = true
    stub_webgpu
    join_room

    expect(page).to have_css(".live-pro-call-controls__captions-combo")
    captions_toggle =
      find(".live-pro-call-controls__captions-combo .live-pro-call-controls__combo-main")
    expect(captions_toggle).to have_css("svg.d-icon-far-closed-captioning")
    captions_toggle.click
    expect(page).to have_css(
      ".live-pro-call-controls__captions-combo .live-pro-call-controls__combo-main.--active svg.d-icon-closed-captioning",
    )
    expect(page).to have_css(".live-pro-captions", visible: :all)

    captions_toggle.click
    expect(page).to have_no_css(
      ".live-pro-call-controls__captions-combo .live-pro-call-controls__combo-main.--active",
    )
    expect(captions_toggle).to have_css("svg.d-icon-far-closed-captioning")
    expect(page).to have_no_css(".live-pro-captions", visible: :all)

    find("button[data-identifier='live-pro-room-menu']").click
    within(".fk-d-menu[data-identifier='live-pro-room-menu']") do
      expect(page).to have_no_content(I18n.t("js.live_pro.transcript.start"))
    end
    find("button[data-identifier='live-pro-room-menu']").click

    open_captions_menu
    within(".fk-d-menu[data-identifier='live-pro-captions-menu']") do
      expect(page).to have_button(I18n.t("js.live_pro.transcript.start"))
      click_button(I18n.t("js.live_pro.caption_settings.title"))
    end
    expect(page).to have_css(".live-pro-caption-settings-modal")

    within(".live-pro-caption-settings-modal") do
      expect(page).to have_css(
        ".live-pro-caption-settings__description",
        text: I18n.t("js.live_pro.caption_settings.description"),
      )
      expect(page).to have_css(".live-pro-caption-settings__languages")
      expect(find(".live-pro-caption-settings__model-select")["aria-labelledby"]).to eq(
        "live-pro-caption-settings-model-label",
      )
      expect(page).to have_no_css(".d-toggle-switch")
    end

    expect(model_menu).to have_value(I18n.t("js.live_pro.caption_settings.models.cohere_2_nano"))
    expect(page.evaluate_script("localStorage.getItem('live-pro:stt-model') === null")).to eq(true)

    menu = model_menu
    menu.expand
    expect(page).to have_css(".live-pro-stt-model-option__description", count: 4)
    expect(page).to have_css(".live-pro-stt-model-option__languages", count: 4)
    expect(page).to have_css(
      ".live-pro-stt-model-option[data-model='cohere_2_nano'] .live-pro-stt-model-option__check",
    )
    menu.option(".live-pro-stt-model-option[data-model='ultra']").click

    expect(model_menu).to have_value(I18n.t("js.live_pro.caption_settings.models.ultra"))
    expect(page.evaluate_script("localStorage.getItem('live-pro:stt-model')")).to eq("ultra")
  end
end
