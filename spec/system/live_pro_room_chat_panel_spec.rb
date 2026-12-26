# frozen_string_literal: true

require_relative "../support/live_pro_fake_media"

describe "Live room chat panel" do
  fab!(:user)
  fab!(:admin)
  fab!(:channel, :chat_channel) { Fabricate(:chat_channel, threading_enabled: true) }
  fab!(:room) do
    Fabricate(
      :live_pro_room,
      name: "Team Room",
      creator: admin,
      public: true,
      chat_channel_id: channel.id,
      chat_idle_minutes: 15,
    )
  end

  let(:chat_panel) { PageObjects::Components::LiveProRoomChatPanel.new }

  before do
    SiteSetting.chat_allow_uploads = true
    SiteSetting.live_pro_enabled = true
    SiteSetting.live_pro_mesh_privacy_warning_enabled = false
    SiteSetting.live_pro_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
    chat_system_bootstrap(user, [channel])
    sign_in(user)
    install_live_pro_fake_media
  end

  it "renders an existing session thread through chat's own thread UI and posts through it" do
    LivePro::ChatSession.post_message!(room, admin, "hi from admin")

    visit("/live-pro/r/#{room.slug}?chat=true")
    click_button(I18n.t("js.live_pro.room.join"))
    # The panel slides in; typing into it mid-animation can miss the composer.
    wait_for_animation(find(".chat-side-panel"))

    # The real chat thread component, not a re-implementation.
    expect(page).to have_css(".live-pro-chat .chat-thread")
    expect(page).to have_css(".live-pro-chat .chat-message-text", text: "hi from admin")

    # The native composer posts through chat's own API.
    find(".live-pro-chat .chat-composer__input").fill_in(with: "hello from the room")
    find(".live-pro-chat .chat-composer__input").send_keys(:enter)

    expect(page).to have_css(".live-pro-chat .chat-message-text", text: "hello from the room")

    # The message renders staged before the create request lands — wait for
    # the server to actually persist it.
    try_until_success do
      expect(
        Chat::Message.where(chat_channel_id: channel.id).order(:created_at).last&.message,
      ).to eq("hello from the room")
    end
  end

  it "keeps followed hidden channels out of Chat after posting from a room" do
    SiteSetting.live_pro_hidden_chat_channels = channel.id.to_s
    visit("/live-pro/r/#{room.slug}?chat=true")
    click_button(I18n.t("js.live_pro.room.join"))
    wait_for_animation(find(".chat-side-panel"))
    chat_panel.compose("in the room").send_message
    expect(chat_panel).to have_thread
    chat_panel.compose("native reply").send_message
    expect(chat_panel).to have_message("native reply")
    expect(page).to have_no_css(".live-pro-chat__open-in-chat, .chat-composer__broadcast-option")
    expect(page).to have_no_css(".sidebar-section-link.channel-#{channel.id}")
    try_until_success do
      expect(channel.chat_messages.order(:id).last.message).to eq("native reply")
    end

    find(".live-pro-room-page__leave").click
    visit(channel.threads.first.relative_url)
    expect(page).to have_current_path("/live-pro/r/#{room.slug}", ignore_query: true)
    expect(page).to have_button(I18n.t("js.live_pro.room.join"))
    expect(page).to have_no_css(".sidebar-section-link.channel-#{channel.id}")
  end

  it "opens the hidden thread on mobile without offering a link out to Chat", mobile: true do
    channel.remove(user)
    SiteSetting.live_pro_hidden_chat_channels = channel.id.to_s
    LivePro::ChatSession.post_message!(room, admin, "mobile conversation")
    visit("/live-pro/r/#{room.slug}?chat=true")
    click_button(I18n.t("js.live_pro.room.join"))
    expect(chat_panel).to have_message("mobile conversation")
    expect(page).to have_no_css(".live-pro-chat__open-in-chat, .chat-composer__broadcast-option")
  end

  it "shows the export action to a designated manager in the native thread" do
    SiteSetting.live_pro_hidden_chat_channels = channel.id.to_s
    SiteSetting.live_pro_hidden_chat_manager_groups = Fabricate(:group, users: [user]).id.to_s
    state = LivePro::ChatSession.post_message!(room, admin, "meeting notes")
    visit(Chat::Thread.find(state[:thread_id]).relative_url)
    expect(page).to have_css(
      ".live-pro-chat__export[href='/live-pro/chat_threads/#{state[:thread_id]}/export.csv']",
    )
  end

  it "opens the chat panel by default after joining a stage room" do
    stage_room =
      Fabricate(
        :live_pro_room,
        name: "Stage Team Room",
        creator: admin,
        public: true,
        room_type: LivePro::Room::ROOM_TYPE_STAGE,
        chat_channel_id: channel.id,
      )

    visit("/live-pro/r/#{stage_room.slug}")
    click_button(I18n.t("js.live_pro.room.join"))

    expect(page).to have_css(".chat-side-panel .live-pro-chat")
    expect(page).to have_current_path("/live-pro/r/#{stage_room.slug}")
  end

  it "keeps the chat panel closed by default after joining an open room" do
    visit("/live-pro/r/#{room.slug}")
    click_button(I18n.t("js.live_pro.room.join"))

    expect(page).to have_css(".live-pro-room-page__leave")
    expect(page).to have_no_css(".chat-side-panel")
  end

  it "lets the user start a conversation with the full composer" do
    visit("/live-pro/r/#{room.slug}?chat=true")
    click_button(I18n.t("js.live_pro.room.join"))
    wait_for_animation(find(".chat-side-panel"))

    expect(chat_panel).to have_toolbar
    chat_panel.compose("kicking things off").send_message

    expect(chat_panel).to have_thread
    expect(chat_panel).to have_message("kicking things off")
    chat_panel.compose("a follow-up").send_message
    expect(chat_panel).to have_message("a follow-up")
  end

  it "lets the user start a conversation with an attachment" do
    visit("/live-pro/r/#{room.slug}?chat=true")
    click_button(I18n.t("js.live_pro.room.join"))
    wait_for_animation(find(".chat-side-panel"))

    chat_panel.attach(file_from_fixtures("logo.png").path)
    expect(chat_panel).to have_attachment
    chat_panel.send_message

    expect(chat_panel).to have_thread
    expect(chat_panel).to have_image_message
  end

  it "keeps the user's draft when another participant starts the conversation" do
    visit("/live-pro/r/#{room.slug}?chat=true")
    click_button(I18n.t("js.live_pro.room.join"))
    wait_for_animation(find(".chat-side-panel"))
    chat_panel.compose("my unfinished message")

    using_session(:other_participant) do
      sign_in(admin)
      install_live_pro_fake_media
      visit("/live-pro/r/#{room.slug}?chat=true")
      click_button(I18n.t("js.live_pro.room.join"))
      wait_for_animation(find(".chat-side-panel"))
      chat_panel.compose("hello from the other participant").send_message
      expect(chat_panel).to have_thread
    end

    expect(chat_panel).to have_thread
    expect(chat_panel).to have_message("hello from the other participant")
    expect(chat_panel).to have_draft("my unfinished message")
    chat_panel.send_message
    expect(chat_panel).to have_message("my unfinished message")
  end

  it "lets a stage listener zoom without closing chat or hiding the audience",
     mobile: true,
     allow_network: ["*.local"] do
    SiteSetting.live_pro_stun_servers = ""
    room.update!(room_type: LivePro::Room::ROOM_TYPE_STAGE)
    LivePro::ChatSession.post_message!(room, admin, "Stage chat")

    using_session(:presenter) do
      sign_in(admin)
      install_live_pro_fake_media
      visit("/live-pro/r/#{room.slug}")
      click_button(I18n.t("js.live_pro.room.join"))
      expect(chat_panel).to have_message("Stage chat")
      click_button(I18n.t("js.live_pro.chat.close"))
      click_button(I18n.t("js.live_pro.video.screen_share_start"))
      expect(page).to have_button(I18n.t("js.live_pro.video.zoom"))
      click_button(I18n.t("js.live_pro.video.focus_share"))
      expect(page).to have_css(".live-pro-video-tile.--self.--focused video")
    end

    visit("/live-pro/r/#{room.slug}")
    click_button(I18n.t("js.live_pro.room.join"))
    expect(chat_panel).to have_message("Stage chat")
    click_button(I18n.t("js.live_pro.video.zoom"))
    find(".live-pro-screen-viewer__zoom-in").click
    expect(page).to have_css(".live-pro-screen-viewer__zoom output", text: "125%")
    expect(page).to have_css(".live-pro-room-page__audience")
    click_button(I18n.t("js.live_pro.video.focus_share"))
    expect(page).to have_no_css(".live-pro-room-page__audience")
    expect(page).to have_css(".live-pro-screen-zoom-trigger.--zoomed")
    expect(chat_panel).to have_message("Stage chat")
    click_button(I18n.t("js.live_pro.video.restore_layout"))
    expect(page).to have_css(".live-pro-room-page__audience")
  end

  it "focuses a remote share while keeping chat usable", allow_network: ["*.local"] do
    SiteSetting.live_pro_stun_servers = ""
    page.current_window.resize_to(1440, 900)
    LivePro::ChatSession.post_message!(room, admin, "Can you see my screen?")

    using_session(:presenter) do
      sign_in(admin)
      install_live_pro_fake_media
      visit("/live-pro/r/#{room.slug}")
      click_button(I18n.t("js.live_pro.room.join"))
      click_button(I18n.t("js.live_pro.video.screen_share_start"))
      expect(page).to have_button(I18n.t("js.live_pro.video.screen_share_stop"))
      expect(page).to have_no_css(".live-pro-video-tile__focus-share")
    end

    visit("/live-pro/r/#{room.slug}")
    click_button(I18n.t("js.live_pro.room.join"))
    expect(page).to have_css(".live-pro-room-page__presentation-rail")
    expect(page).to have_no_css(".live-pro-screen-viewer__zoom")
    click_button(I18n.t("js.live_pro.video.zoom"))
    find(".live-pro-screen-viewer__zoom-in").click
    expect(page).to have_css(".live-pro-screen-viewer__zoom output", text: "125%")
    expect(page).to have_css(".live-pro-room-page__presentation-rail")
    expect(page).to have_no_css(".chat-side-panel")
    click_button(I18n.t("js.live_pro.video.focus_share"))
    expect(page).to have_css(".live-pro-video-tile", count: 1)
    expect(chat_panel).to have_message("Can you see my screen?")
    wait_for_animation(find(".chat-side-panel"))
    try_until_success do
      expect(
        page.evaluate_script("document.querySelector('.live-pro-screen-viewer video').videoWidth"),
      ).to be > 0
    end
    chat_panel.compose("Yes I can").send_message
    expect(chat_panel).to have_message("Yes I can")
    expect(page).to have_no_css(".live-pro-screen-viewer__zoom")
    expect(page).to have_css(".live-pro-screen-zoom-trigger.--zoomed")
    page.driver.with_browser_page do |browser|
      browser.mouse.move(400, 300)
      browser.mouse.down
      browser.mouse.move(1100, 750, steps: 5)
      browser.mouse.up
    end
    try_until_success do
      shift = page.evaluate_script(<<~JS)
        (() => {
          const video = document.querySelector(".live-pro-screen-viewer video");
          const matrix = new DOMMatrix(getComputedStyle(video).transform);
          return matrix.e / video.clientWidth;
        })()
      JS
      expect(shift).to be_within(0.001).of(0.125)
    end
    click_button(I18n.t("js.live_pro.video.zoom"))
    11.times { find(".live-pro-screen-viewer__zoom-in").click }
    expect(page).to have_css(".live-pro-screen-viewer__zoom output", text: "400%")
    expect(page).to have_css(".live-pro-screen-viewer__zoom-in:disabled")
    find(".live-pro-screen-viewer__reset").click
    expect(page).to have_css(".live-pro-screen-viewer__zoom output", text: "100%")
    expect(page).to have_css(".live-pro-screen-viewer__zoom-out:disabled")
    find(".live-pro-screen-viewer__viewport").click
    expect(page).to have_no_css(".live-pro-screen-viewer__zoom")
    page.current_window.resize_to(390, 844)
    expect(chat_panel).to have_message("Yes I can")
    expect(page.evaluate_script(<<~JS)).to eq(true)
        document.querySelector(".live-pro-screen-viewer").getBoundingClientRect().bottom <=
          document.querySelector(".chat-side-panel").getBoundingClientRect().top
      JS
    find(".live-pro-screen-viewer__exit").click
    expect(page).to have_css(".live-pro-room-page__presentation-rail")
    expect(page).to have_no_css(".chat-side-panel")
    click_button(I18n.t("js.live_pro.video.focus_share"))
    expect(page).to have_css(".live-pro-room-page.--share-only")
    using_session(:presenter) { click_button(I18n.t("js.live_pro.video.screen_share_stop")) }
    expect(page).to have_no_css(".live-pro-screen-viewer")
    expect(page).to have_css(".live-pro-room-page__grid")
  end
end
