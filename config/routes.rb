# frozen_string_literal: true

LivePro::Engine.routes.draw do
  resources :rooms do
    member do
      post :invite_agent
      post :join
      post :heartbeat
      delete :leave
      get :participants
      post :signal
      get :chat_session
      post :chat_session, action: :ensure_chat_session, as: :ensure_chat_session
      post :chat_message
      post :toggle_mute
      post :state
      post :livekit_token
      post :recording, action: :start_recording, as: :start_recording
      delete :recording, action: :stop_recording, as: :stop_recording
      delete :kick
      post :flag
      post :reaction
      post :request_to_speak
      delete :request_to_speak, action: :withdraw_request_to_speak, as: :withdraw_request_to_speak
      post :invite_to_speak
      delete :invite_to_speak, action: :withdraw_speak_invitation, as: :withdraw_speak_invitation
      post :accept_speak_invitation
      post :step_down
      post :mute_participant
    end

    resources :memberships, controller: "room_memberships", only: %i[index create update destroy]

    resources :invites, only: %i[create] do
      collection { get :suggestions }
    end
  end

  resources :calls, only: %i[create]

  get "agents" => "agents#index"

  # LiveKit server webhooks — machine-to-machine, authenticated by the
  # signature on the request body, not by a user session.
  post "livekit/webhook" => "livekit_webhooks#create"

  get "contacts" => "contacts#index"
  get "chat_channels/:channel_id/room" => "chat_threads#room", :constraints => { channel_id: /\d+/ }
  get "chat_threads/:id/export" => "chat_threads#export", :constraints => { id: /\d+/ }
  get "chat_threads/:id" => "chat_threads#show", :constraints => { id: /\d+/ }
  get "r/:slug" => "page#show", :format => false
  get "r/:slug/invited-by/:username" => "page#show",
      :format => false,
      :constraints => {
        username: RouteFormat.username,
      }
end

Discourse::Application.routes.draw do
  scope "/admin/plugins/discourse-live-pro", constraints: AdminConstraint.new do
    scope format: false do
      get "/live-pro-rooms" => "live_pro/admin#index"
      get "/live-pro-rooms/new" => "live_pro/admin#new"
      get "/live-pro-rooms/:id" => "live_pro/admin#edit"
      get "/live-pro-dashboard" => "live_pro/admin#index"
      get "/live-pro-recordings" => "live_pro/admin#index"
    end

    scope format: :json do
      get "/rooms" => "live_pro/admin_rooms#index"
      get "/rooms/:id" => "live_pro/admin_rooms#show"
      post "/rooms" => "live_pro/admin_rooms#create"
      put "/rooms/:id" => "live_pro/admin_rooms#update"
      delete "/rooms/:id" => "live_pro/admin_rooms#destroy"
      post "/rooms/:id/end_call" => "live_pro/admin_rooms#end_call"

      get "/stats/overview" => "live_pro/admin_stats#overview"
      get "/stats/rooms" => "live_pro/admin_stats#rooms"
      get "/stats/users" => "live_pro/admin_stats#users"

      get "/livekit/status" => "live_pro/admin_livekit#status"
      post "/livekit/probe" => "live_pro/admin_livekit#probe"

      get "/recordings" => "live_pro/admin_recordings#index"
    end
  end
end
