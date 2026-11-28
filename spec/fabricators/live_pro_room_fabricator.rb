# frozen_string_literal: true
Fabricator(:live_pro_room, class_name: "LivePro::Room") do
  name { sequence(:live_pro_room_name) { |i| "Live #{i}" } }
  public { false }
  creator { Fabricate(:user) }
end

Fabricator(:live_pro_ephemeral_room, from: :live_pro_room) do
  ephemeral true
  last_occupied_at { Time.current }
end
