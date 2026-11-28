# frozen_string_literal: true

Fabricator(:live_pro_session, class_name: "LivePro::Session") do
  user
  room { Fabricate(:live_pro_room) }
  joined_at { 1.hour.ago }
  left_at { Time.current }
end
