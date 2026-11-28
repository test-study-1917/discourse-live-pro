# frozen_string_literal: true

RSpec.describe "Live Pro alongside bundled Live" do
  fab!(:admin)
  fab!(:callee, :user)
  fab!(:pro_room) { Fabricate(:live_pro_room, name: "Pro room", slug: "same-room", public: true) }
  fab!(:stock_room) do
    Fabricate(:live_room, id: pro_room.id, name: "Stock room", slug: pro_room.slug, public: true)
  end

  before { sign_in(admin) }

  it "serves only enabled rooms under all four switch combinations" do
    [false, true].product([false, true])
      .each do |stock_enabled, pro_enabled|
        SiteSetting.live_enabled = stock_enabled
        SiteSetting.live_pro_enabled = pro_enabled

        get "/live/r/#{stock_room.slug}"
        expect(response.status).to eq(stock_enabled ? 200 : 404)
        get "/live-pro/r/#{pro_room.slug}"
        expect(response.status).to eq(pro_enabled ? 200 : 404)

        get "/admin/plugins/live/rooms.json"
        expect(response.status).to eq(stock_enabled ? 200 : 404)
        if stock_enabled
          expect(response.parsed_body["rooms"].pluck("name")).to include(stock_room.name)
        end

        get "/admin/plugins/discourse-live-pro/rooms.json"
        expect(response.status).to eq(pro_enabled ? 200 : 404)
        expect(response.parsed_body["rooms"].pluck("name")).to include(pro_room.name) if pro_enabled
      end
  end

  it "preserves the bundled redirect and cooks distinct hashtags for the same slug" do
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_enabled = true

    get "/voice/r/#{stock_room.slug}?join"
    expect(response).to redirect_to("/live/r/#{stock_room.slug}?join")

    cooked = PrettyText.cook("#same-room::room #same-room::live-pro-room", user_id: admin.id)
    expect(
      Nokogiri::HTML5.fragment(cooked).css(".hashtag-cooked").map { |link| link["href"] },
    ).to eq(["/live/r/#{stock_room.slug}", "/live-pro/r/#{pro_room.slug}"])
  end

  it "only publishes, expires and closes Pro presence when Pro is disabled" do
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_enabled = true
    SiteSetting.enable_user_status = true
    SiteSetting.live_pro_auto_status_enabled = true

    post "/live/rooms/#{stock_room.id}/join.json", params: { skip_status: true }
    expect(response.status).to eq(200)

    messages = MessageBus.track_publish { post "/live-pro/rooms/#{pro_room.id}/join.json" }
    expect(response.status).to eq(200)
    session_token = response.parsed_body.fetch("participant_session_id")
    expect(messages.map(&:channel)).to include(LivePro.room_channel(pro_room.id))
    expect(messages.map(&:channel)).not_to include(Live.room_channel(stock_room.id))

    SiteSetting.live_enabled = false
    expect(admin.reload.user_status.emoji).to eq(LivePro::UserStatusManager::EMOJI)
    SiteSetting.live_enabled = true

    stock_badge = Badge.find_by!(name: "Mic Check")
    pro_badge = Badge.find_by!(name: "Live Pro Mic Check")
    expect(stock_badge).to be_enabled
    expect(pro_badge).to be_enabled

    SiteSetting.live_pro_enabled = false

    expect(admin.reload.user_status).to be_nil
    expect(stock_badge.reload).to be_enabled
    expect(pro_badge.reload).not_to be_enabled
    expect(Live::ParticipantTracker.user_ids(stock_room.id)).to eq([admin.id])
    expect(LivePro::ParticipantTracker.user_ids(pro_room.id)).to be_empty
    expect(
      LivePro::ParticipantTracker.valid_participant_session?(pro_room.id, admin.id, session_token),
    ).to eq(false)
    expect(Live::Session.orphaned.where(room_id: stock_room.id, user_id: admin.id)).to exist
    expect(LivePro::Session.orphaned.where(room_id: pro_room.id, user_id: admin.id)).not_to exist
  end

  it "only marks the invitations for the room the user actually joined" do
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_enabled = true

    post "/live/rooms/#{stock_room.id}/invites.json", params: { usernames: [callee.username] }
    expect(response.status).to eq(200)
    post "/live-pro/rooms/#{pro_room.id}/invites.json", params: { usernames: [callee.username] }
    expect(response.status).to eq(200)

    sign_in(callee)
    post "/live-pro/rooms/#{pro_room.id}/join.json"
    expect(response.status).to eq(200)

    expect(
      callee.notifications.where(notification_type: Notification.types[:live_invitation]),
    ).to exist(read: false)
    expect(
      callee.notifications.where(notification_type: Notification.types[:live_pro_invitation]),
    ).to exist(read: true)
  end

  it "keeps LiveKit room names and bot accounts distinct with identical settings" do
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_enabled = true
    SiteSetting.live_livekit_room_prefix = SiteSetting.live_pro_livekit_room_prefix = "example"
    SiteSetting.live_livekit_url = SiteSetting.live_pro_livekit_url = "wss://test.livekit.cloud"
    SiteSetting.live_livekit_api_key = SiteSetting.live_pro_livekit_api_key = "key"
    SiteSetting.live_livekit_api_secret = SiteSetting.live_pro_livekit_api_secret = "secret"
    SiteSetting.live_livekit_agent_enabled = true
    SiteSetting.live_pro_livekit_agent_enabled = true

    stock_name = Live::Livekit.room_name(stock_room)
    pro_name = LivePro::Livekit.room_name(pro_room)
    expect(LivePro::Livekit.room_id_from_name(stock_name)).to be_nil
    expect(Live::Livekit.room_id_from_name(pro_name)).to be_nil
    expect(Live::AgentBot.user.id).not_to eq(LivePro::AgentBot.user.id)
  end

  it "links each plugin's chat thread back to the correct room" do
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_enabled = true
    SiteSetting.chat_enabled = true
    channel = Fabricate(:chat_channel, threading_enabled: true)
    stock_room.update!(chat_channel_id: channel.id)
    pro_room.update!(chat_channel_id: channel.id)

    Live::ChatSession.post_message!(stock_room, admin, "Bundled Live")
    LivePro::ChatSession.post_message!(pro_room, admin, "Live Pro")
    stock_thread_id = Live::ChatSession.state(stock_room).fetch(:thread_id)
    pro_thread_id = LivePro::ChatSession.state(pro_room).fetch(:thread_id)
    expect(pro_thread_id).not_to eq(stock_thread_id)

    get "/live-pro/chat_threads/#{stock_thread_id}.json"
    expect(response.status).to eq(404)
    get "/live/chat_threads/#{pro_thread_id}.json"
    expect(response.status).to eq(404)
    get "/live-pro/chat_threads/#{pro_thread_id}.json"
    expect(response.parsed_body.fetch("slug")).to eq(pro_room.slug)
    get "/live/chat_threads/#{stock_thread_id}.json"
    expect(response.parsed_body.fetch("slug")).to eq(stock_room.slug)
  end
end
