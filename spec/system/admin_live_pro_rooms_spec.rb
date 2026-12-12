# frozen_string_literal: true

describe "Admin live rooms" do
  fab!(:admin)
  fab!(:creator, :user)
  fab!(:room) { Fabricate(:live_pro_room, name: "Town hall", creator:) }

  let(:user_card) { PageObjects::Components::UserCard.new }

  before do
    SiteSetting.live_pro_enabled = true
    sign_in(admin)
  end

  it "lists thread-enabled chat channels and saves the selected channel" do
    25.times { |index| Fabricate(:chat_channel, name: "General #{index}", threading_enabled: false) }
    channel = Fabricate(:chat_channel, name: "Workshop", threading_enabled: true)
    chat_system_bootstrap(admin, [channel])
    visit("/admin/plugins/discourse-live-pro/live-pro-rooms")
    find(".live-pro-rooms__name-link", text: room.name).click

    expect(page).to have_select("chat_channel_id", with_options: [channel.name])
    expect(page).to have_no_select("chat_channel_id", with_options: ["General 0"])
    select(channel.name, from: "chat_channel_id")
    find(".live-pro-room-form__submit").click
    expect(page).to have_css(".live-pro-rooms__name-link", text: room.name)
    expect(room.reload.chat_channel_id).to eq(channel.id)
  end

  it "shows the room creator and opens their user card" do
    visit("/admin/plugins/discourse-live-pro/live-pro-rooms")

    creator_link = find(".live-pro-rooms__creator-link", text: creator.username)
    creator_link.click

    expect(user_card).to be_showing_user(creator.username)
  end
end
