# frozen_string_literal: true

require "rails_helper"

RSpec.describe LivePro::HiddenChatChannels do
  fab!(:user)
  fab!(:manager, :user)
  fab!(:admin)
  fab!(:group) { Fabricate(:group, users: [manager]) }
  fab!(:channel) { Fabricate(:chat_channel, threading_enabled: true) }
  fab!(:other) { Fabricate(:chat_channel, threading_enabled: true, chatable: channel.chatable) }
  fab!(:room) { Fabricate(:live_pro_room, chat_channel_id: channel.id, public: true) }

  before do
    SiteSetting.live_pro_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
    SiteSetting.live_pro_hidden_chat_channels = channel.id.to_s
    SiteSetting.live_pro_hidden_chat_manager_groups = group.id.to_s
  end

  it "hides a followed channel from discovery and search without breaking native room access" do
    sign_in(user)
    other.add(user)
    LivePro::ChatSession.start!(room, user)
    get "/chat/api/channels.json"
    expect(response.parsed_body["channels"].pluck("id")).to include(other.id)
    expect(response.parsed_body["channels"].pluck("id")).not_to include(channel.id)
    expect(Chat::ChannelFetcher.all_secured_channel_ids(user.guardian)).to contain_exactly(other.id)
    expect(Chat::ChannelFetcher.allowed_channels(user.guardian)).not_to include(channel)

    SearchIndexer.enable
    shared = Fabricate(:chat_message, chat_channel: other, message: "voicechatsearch outside")
    hidden = Fabricate(:chat_message, chat_channel: channel, message: "voicechatsearch inside")
    [shared, hidden].each { |message| SearchIndexer.index(message, force: true) }
    search = Chat::SearchMessage.call(guardian: user.guardian, params: { query: "voicechatsearch" })
    expect(search.messages).to contain_exactly(shared)

    get "/chat/api/channels/#{channel.id}.json"
    expect(response.parsed_body.dig("channel", "meta", "live_pro_hidden")).to eq(true)
    expect(Chat::ChannelFetcher.allowed_channels(manager.guardian)).to include(channel)
    expect(Chat::ChannelFetcher.allowed_channels(admin.guardian)).to include(channel)

    SiteSetting.live_pro_hidden_chat_channels = "#{channel.id}|#{other.id}"
    expect(Chat::ChannelFetcher.all_secured_channel_ids(user.guardian)).to be_empty
    SiteSetting.live_pro_hidden_chat_channels = ""
    expect(Chat::ChannelFetcher.all_secured_channel_ids(user.guardian)).to contain_exactly(
      channel.id,
      other.id,
    )
  end

  it "keeps native mentions for managers only and suppresses watched replies for other members" do
    channel.add(user)
    channel.add(manager)
    message =
      Fabricate(
        :chat_message,
        chat_channel: channel,
        user: admin,
        message: "Hello @#{user.username} and @#{manager.username}",
      )
    result = Chat::Notifier.new(message, message.created_at).notify_new
    expect(result[:direct_mentions]).to contain_exactly(manager.id)

    state = LivePro::ChatSession.post_message!(room, admin, "a new conversation")
    reply =
      Fabricate(:chat_message, chat_channel: channel, thread_id: state[:thread_id], user: admin)
    [user, manager].each do |member|
      Chat::UserChatThreadMembership.create!(
        user: member,
        thread_id: state[:thread_id],
        notification_level: :watching,
      )
    end
    Jobs::Chat::NotifyWatching.new.execute(chat_message_id: reply.id, except_user_ids: [admin.id])
    expect(
      Notification.where(notification_type: Notification.types[:chat_watched_thread]).pluck(
        :user_id,
      ),
    ).to contain_exactly(manager.id)
  end

  it "resolves shared channels by message or thread instead of picking an arbitrary room" do
    sign_in(user)
    path = "/live-pro/chat_channels/#{channel.id}/room.json"
    get path
    expect(response.parsed_body["slug"]).to eq(room.slug)
    second = Fabricate(:live_pro_room, public: true, chat_channel_id: channel.id)
    state = LivePro::ChatSession.post_message!(second, admin, "in the other room")
    get path
    expect(response.parsed_body["slug"]).to be_nil
    get path, params: { message_id: state[:message_id] }
    expect(response.parsed_body["slug"]).to eq(second.slug)
    get path, params: { thread_id: state[:thread_id] }
    expect(response.parsed_body["slug"]).to eq(second.slug)
  end

  it "limits removal and CSV downloads to the configured channel and session" do
    state = LivePro::ChatSession.post_message!(room, user, "opening line")
    reply =
      Fabricate(
        :chat_message,
        chat_channel: channel,
        thread_id: state[:thread_id],
        message: "=1+1",
        user: user,
      )
    file = Fabricate(:upload)
    UploadReference.create!(upload: file, target: reply)
    unrelated = Fabricate(:chat_message, chat_channel: other, user: user)
    Fabricate(:chat_message, chat_channel: channel, user: user)
    path = "/live-pro/chat_threads/#{state[:thread_id]}/export.csv"

    sign_in(user)
    get path
    expect(response.status).to eq(403)
    sign_in(manager)
    get path
    expect(response.status).to eq(200)
    rows = CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
    expect(rows.size).to eq(2)
    expect(rows.first["message"]).to include("opening line")
    expect(rows[1]["message"]).to eq("'=1+1")
    expect(rows[1]["attachments"]).to include(file.url)
    expect(rows[1]["room"]).to eq(room.name)
    expect(rows[1]["username"]).to eq(user.username)
    expect(manager.guardian.can_delete_chat?(unrelated, other.chatable)).to eq(false)
    expect(
      Chat::TrashMessage.call(
        guardian: manager.guardian,
        params: {
          channel_id: channel.id,
          message_id: reply.id,
        },
      ),
    ).to be_success
    SiteSetting.live_pro_hidden_chat_channels = ""
    get path
    expect(response.status).to eq(403)
  end
end
