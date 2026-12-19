# frozen_string_literal: true

RSpec.describe "Live Pro admin navigation" do
  fab!(:admin)

  before { sign_in(admin) }

  it "can be enabled from its own settings without enabling bundled Live" do
    visit("/admin/plugins/discourse-live-pro/settings")

    settings = PageObjects::Pages::AdminSiteSettings.new
    expect(settings.bool_setting_checkbox("live_pro_enabled")).not_to be_checked
    settings.toggle_bool_setting("live_pro_enabled")
    expect(settings.find_setting("live_pro_enabled")).to have_no_css(".setting-controls__ok")

    page.refresh
    expect(settings.bool_setting_checkbox("live_pro_enabled")).to be_checked
    expect(SiteSetting.live_enabled).to eq(false)
    expect(page).to have_css(".admin-plugin-config-page__top-nav-item", count: 4)
  end

  it "allows an administrator to select a threaded channel by name" do
    SiteSetting.live_pro_enabled = true
    SiteSetting.chat_enabled = true
    channel = Fabricate(:chat_channel, threading_enabled: true)
    visit("/admin/plugins/discourse-live-pro/settings")
    settings = PageObjects::Pages::AdminSiteSettings.new
    setting = "live_pro_hidden_chat_channels"
    settings.select_list_values(setting, [channel.id.to_s])
    settings.save_setting(setting)
    try_until_success { expect(SiteSetting.live_pro_hidden_chat_channels).to eq(channel.id.to_s) }
    page.refresh
    expect(settings.find_setting(setting)).to have_text(channel.title)
    expect(settings.find_setting("live_pro_hidden_chat_manager_groups")).to be_visible
  end

  it "highlights only the current configuration tab" do
    SiteSetting.live_pro_enabled = true
    visit("/admin/plugins/discourse-live-pro/settings")

    tabs = ".admin-plugin-config-page__top-nav-item"
    expect(page).to have_css(tabs, count: 4)
    expect(page).to have_css("#{tabs}.active", count: 1)
    expect(page).to have_css(
      "#{tabs}.active",
      text: I18n.t("admin_js.admin.plugins.change_settings_short"),
    )

    %w[reports_title rooms_title recordings_title].each do |label|
      title = I18n.t("js.live_pro.admin.#{label}")
      find(tabs, text: title, exact_text: true).click

      expect(page).to have_css("#{tabs}.active", count: 1)
      expect(page).to have_css("#{tabs}.active", text: title)
    end

    find(tabs, text: I18n.t("admin_js.admin.plugins.change_settings_short"), exact_text: true).click
    expect(page).to have_css("#{tabs}.active", count: 1)
    expect(page).to have_css(
      "#{tabs}.active",
      text: I18n.t("admin_js.admin.plugins.change_settings_short"),
    )
  end
end
