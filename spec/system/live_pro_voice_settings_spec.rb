# frozen_string_literal: true

require_relative "../support/live_pro_fake_media"

describe "Voice settings" do
  with_select_controls(false)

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

  it "offers audio processing controls and toggles echo cancellation independently" do
    join_room
    open_voice_settings

    within(".live-pro-voice-settings") do
      expect(page).to have_css(".live-pro-voice-settings__noise-suppression-select")
      expect(page).to have_content(I18n.t("js.live_pro.voice_settings.echo_cancellation"))
      expect(page).to have_content(I18n.t("js.live_pro.voice_settings.auto_gain_control"))
    end

    ec_toggle =
      PageObjects::Components::DToggleSwitch.new(".live-pro-voice-settings__echo-cancellation-toggle")
    agc_toggle =
      PageObjects::Components::DToggleSwitch.new(".live-pro-voice-settings__auto-gain-toggle")

    expect(ec_toggle.checked?).to eq(true)
    expect(agc_toggle.checked?).to eq(true)

    ec_toggle.toggle
    expect(ec_toggle.unchecked?).to eq(true)
    expect(agc_toggle.checked?).to eq(true)
  end

  # These run the real engine pipelines (wasm fetch, worklet ready
  # handshake), so the "AI" assertions only pass once the filter is genuinely
  # running — the modal spec covers DTLN, the submenu spec covers RNNoise.
  it "enables AI noise cancellation from the voice settings modal and shows the mic badge" do
    join_room
    click_button(I18n.t("js.live_pro.room.mic_off"))
    expect(page).to have_button(I18n.t("js.live_pro.room.mic_on"))
    open_voice_settings

    mode_select =
      PageObjects::Components::SelectKit.new(".live-pro-voice-settings__noise-suppression-select")
    mode_select.expand
    mode_select.select_row_by_value("ai:dtln")

    expect(page).to have_css(".live-pro-call-controls__ns-badge", wait: 15)
  end

  it "enables AI noise cancellation from the mic dropdown submenu" do
    join_room
    click_button(I18n.t("js.live_pro.room.mic_off"))
    expect(page).to have_button(I18n.t("js.live_pro.room.mic_on"))

    find("button[data-identifier='live-pro-audio-menu']").click
    within(".fk-d-menu[data-identifier='live-pro-audio-menu']") do
      click_button(I18n.t("js.live_pro.voice_settings.noise_suppression"))
    end
    within(".fk-d-menu[data-identifier='live-pro-call-submenu']") do
      click_button(I18n.t("js.live_pro.voice_settings.noise_suppression_modes.ai_rnnoise"))
    end

    expect(page).to have_css(".live-pro-call-controls__ns-badge", wait: 15)
  end
end
