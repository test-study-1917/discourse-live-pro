# frozen_string_literal: true

RSpec.describe "Live and Live Pro in the same browser" do
  fab!(:user)
  fab!(:pro_room) { Fabricate(:live_pro_room, name: "Pro lounge", slug: "lounge", public: true) }
  fab!(:stock_room) do
    Fabricate(:live_room, id: pro_room.id, name: "Live lounge", slug: pro_room.slug, public: true)
  end

  it "keeps each room's sidebar, widget and leave button independent" do
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_enabled = true
    SiteSetting.live_mesh_privacy_warning_enabled = false
    SiteSetting.live_pro_mesh_privacy_warning_enabled = false
    SiteSetting.live_stun_servers = ""
    SiteSetting.live_pro_stun_servers = ""
    sign_in(user)
    install_live_pro_fake_media

    visit("/latest")
    stock_sidebar = PageObjects::Components::LiveSidebar.new
    pro_sidebar = PageObjects::Components::LiveProSidebar.new
    expect(stock_sidebar).to have_room(stock_room.name)
    expect(pro_sidebar).to have_room(pro_room.name)

    stock_sidebar.click_room(stock_room.id)
    expect(page).to have_css(".live-call-widget", text: stock_room.name)
    pro_sidebar.click_room(pro_room.id)
    expect(page).to have_css(".live-pro-call-widget", text: pro_room.name)

    expect(page.evaluate_script(<<~JS)).to eq(true)
        (() => {
          const stock = document.querySelector(".live-call-widget").getBoundingClientRect();
          const pro = document.querySelector(".live-pro-call-widget").getBoundingClientRect();
          return pro.right <= stock.left;
        })()
      JS

    within(".live-pro-call-widget") do
      expect(page).to have_css('[aria-keyshortcuts="Ctrl+Alt+D" i]')
    end
    find("body").send_keys([:control, :alt, "d"])
    within(".live-pro-call-widget") { expect(page).to have_button(I18n.t("js.live_pro.room.mic_on")) }
    find(".live-pro-call-widget__leave").click

    expect(page).to have_no_css(".live-pro-call-widget")
    expect(page).to have_css(".live-call-widget", text: stock_room.name)
    expect(stock_sidebar).to have_active_room(stock_room.id)
    expect(pro_sidebar).to have_no_active_room(pro_room.id)
  end
end
