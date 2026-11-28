# frozen_string_literal: true

require_relative "../support/live_pro_fake_media"

describe "Live mesh privacy warning" do
  fab!(:user)
  fab!(:room) { Fabricate(:live_pro_room, public: true) }

  before do
    user.activate
    SiteSetting.live_pro_enabled = true
    SiteSetting.live_pro_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    sign_in(user)
    install_live_pro_fake_media
  end

  def click_join
    click_button(I18n.t("js.live_pro.room.join"))
  end

  it "gates a mesh join behind the warning" do
    visit("/live-pro/r/#{room.slug}")

    click_join
    expect(page).to have_css(".live-pro-mesh-privacy-warning-modal")
    click_button(I18n.t("js.live_pro.mesh_privacy_warning.cancel"))
    expect(page).to have_no_css(".live-pro-mesh-privacy-warning-modal")
    expect(page).to have_no_css(".live-pro-room-page__leave")

    click_join
    click_button(I18n.t("js.live_pro.mesh_privacy_warning.join"))
    expect(page).to have_css(".live-pro-room-page__leave")
  end

  it "doesn't warn again on a device that opted out" do
    visit("/live-pro/r/#{room.slug}")

    click_join
    find(".live-pro-mesh-privacy-warning-modal__dont-show-again input").click
    click_button(I18n.t("js.live_pro.mesh_privacy_warning.join"))
    expect(page).to have_css(".live-pro-room-page__leave")
    click_button(I18n.t("js.live_pro.room.leave"))

    click_join
    expect(page).to have_css(".live-pro-room-page__leave")
    expect(page).to have_no_css(".live-pro-mesh-privacy-warning-modal")
  end

  it "doesn't warn when disabled site-wide" do
    SiteSetting.live_pro_mesh_privacy_warning_enabled = false

    visit("/live-pro/r/#{room.slug}")

    click_join
    expect(page).to have_css(".live-pro-room-page__leave")
    expect(page).to have_no_css(".live-pro-mesh-privacy-warning-modal")
  end
end
