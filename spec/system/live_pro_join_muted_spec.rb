# frozen_string_literal: true

require_relative "../support/live_pro_fake_media"

RSpec.describe "Joining Live muted", allow_network: ["*.local"] do
  with_select_controls(false)

  fab!(:first_user, :user)
  fab!(:second_user, :user)
  fab!(:room) { Fabricate(:live_pro_room, creator: first_user, public: true, video_enabled: false) }

  before do
    first_user.activate
    second_user.activate
    SiteSetting.live_pro_enabled = true
    SiteSetting.live_enabled = true
    SiteSetting.live_pro_mesh_privacy_warning_enabled = false
    SiteSetting.live_pro_stun_servers = ""
    SiteSetting.live_pro_allowed_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
  end

  def join_muted(user)
    sign_in(user)
    install_live_pro_fake_media(microphone_gain: 0.2)
    page.driver.with_browser_page { |browser_page| browser_page.add_init_script(script: <<~JS) }
        window.liveProTestPeers = [];
        window.RTCPeerConnection = new Proxy(window.RTCPeerConnection, {
          construct(target, args) {
            const peer = new target(...args);
            window.liveProTestPeers.push(peer);
            return peer;
          },
        });
      JS
    visit("/live-pro/r/#{room.slug}")
    click_button(I18n.t("js.live_pro.room.join"))
    expect(page).to have_button(I18n.t("js.live_pro.room.mic_off"))
    expect(page.evaluate_script("window.__liveProFakeMicrophoneRequests")).to eq(0)
  end

  def incoming_audio_energy(greater_than: 0)
    page.evaluate_async_script(<<~JS, greater_than)
      const [minimum, done] = arguments;
      const end = performance.now() + 5000;
      async function sample() {
        let energy = 0;
        for (const peer of window.liveProTestPeers) {
          for (const stat of (await peer.getStats()).values()) {
            if (stat.type === "inbound-rtp" && stat.kind === "audio") {
              energy += stat.totalAudioEnergy || 0;
            }
          }
        }
        const playing = [...document.querySelectorAll(".live-pro-voice-canvas audio")].some(
          (audio) => !audio.muted && !audio.paused
        );
        if ((playing && energy > minimum) || performance.now() >= end) {
          done(playing ? energy : 0);
        } else {
          setTimeout(sample, 50);
        }
      }
      sample();
    JS
  end

  def exercise_join_muted(listener:, speaker:, description:)
    using_session(:speaker) do
      join_muted(speaker)
      click_button(I18n.t("js.live_pro.room.mic_off"))
      expect(page).to have_button(I18n.t("js.live_pro.room.mic_on"))
    end

    using_session(:listener) do
      join_muted(listener)
      expect(incoming_audio_energy).to be > 0
      expect(page.evaluate_script("window.liveProTestPeers[0].localDescription.type")).to eq(
        description,
      )

      page.execute_script("window.__liveProFakeMicrophoneBlocked = true")
      click_button(I18n.t("js.live_pro.room.mic_off"))
      expect(page).to have_css(".live-pro-mic-permission-modal")
      click_button(I18n.t("js.live_pro.mic_permission.ok"))
      expect(page).to have_button(I18n.t("js.live_pro.room.mic_off"))
      heard = incoming_audio_energy
      expect(incoming_audio_energy(greater_than: heard)).to be > heard

      page.execute_script("window.__liveProFakeMicrophoneBlocked = false")
      click_button(I18n.t("js.live_pro.room.mic_off"))
      expect(page).to have_button(I18n.t("js.live_pro.room.mic_on"))
      expect(page.evaluate_script("window.__liveProFakeMicrophoneRequests")).to eq(2)
      expect(page.evaluate_script("window.liveProTestPeers.length")).to eq(1)
    end

    using_session(:speaker) { expect(incoming_audio_energy).to be > 0 }
  end

  it "keeps audio flowing while the offerer denies and then allows microphone access" do
    exercise_join_muted(listener: first_user, speaker: second_user, description: "offer")
  end

  it "keeps audio flowing while the answerer denies and then allows microphone access" do
    exercise_join_muted(listener: second_user, speaker: first_user, description: "answer")
  end
end
