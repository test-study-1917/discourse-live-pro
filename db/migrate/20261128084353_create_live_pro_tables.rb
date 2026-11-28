# frozen_string_literal: true

class CreateLiveProTables < ActiveRecord::Migration[8.1]
  def change
    create_table :live_pro_rooms do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.text :description
      t.text :cooked_description
      t.boolean :public, default: false, null: false
      t.integer :max_participants
      t.bigint :creator_id, null: false
      t.integer :room_type, default: 0, null: false
      t.boolean :video_enabled, default: true, null: false
      t.bigint :chat_channel_id
      t.integer :chat_idle_minutes, default: 15, null: false
      t.boolean :livekit_enabled, default: false, null: false
      t.integer :max_quality_profile
      t.boolean :ephemeral, default: false, null: false
      t.datetime :last_occupied_at
      t.boolean :speak_requests_enabled, default: true, null: false
      t.timestamps

      t.index :slug, unique: true
      t.index :creator_id
      t.index :chat_channel_id
      t.index :id, where: "ephemeral", name: :index_live_pro_rooms_on_ephemeral
    end

    create_table :live_pro_room_memberships do |t|
      t.references :room, null: false, foreign_key: { to_table: :live_pro_rooms }
      t.bigint :user_id, null: false
      t.integer :role, default: 0, null: false
      t.timestamps

      t.index :user_id
      t.index %i[room_id user_id],
              unique: true,
              name: :idx_live_pro_room_memberships_on_room_and_user
    end

    create_table :live_pro_sessions do |t|
      t.bigint :user_id, null: false
      t.bigint :room_id, null: false
      t.datetime :joined_at, null: false
      t.datetime :left_at
      t.timestamps

      t.index :room_id
      t.index %i[room_id joined_at]
      t.index :user_id
      t.index %i[user_id joined_at]
      t.index %i[user_id room_id joined_at]
      t.index :left_at, where: "left_at IS NULL", name: :idx_live_pro_sessions_orphaned
    end

    create_table :live_pro_co_presences do |t|
      t.integer :user_id_1, null: false
      t.integer :user_id_2, null: false
      t.date :date, null: false
      t.integer :total_seconds, default: 0, null: false
      t.integer :session_count, default: 0, null: false
      t.timestamps

      t.check_constraint "user_id_1 < user_id_2", name: :chk_live_pro_co_presences_user_order
      t.index %i[user_id_1 user_id_2 date], unique: true, name: :idx_live_pro_co_presences_unique
      t.index %i[user_id_1 date]
      t.index %i[user_id_2 date]
    end

    create_table :live_pro_invites do |t|
      t.bigint :room_id, null: false
      t.bigint :user_id, null: false
      t.bigint :invited_by_id, null: false
      t.integer :source, default: 0, null: false
      t.datetime :redeemed_at
      t.timestamps

      t.index %i[room_id user_id invited_by_id], unique: true
      t.index %i[user_id room_id]
      t.index %i[invited_by_id user_id],
              where: "redeemed_at IS NOT NULL",
              name: :idx_live_pro_invites_redeemed
    end

    create_table :live_pro_recordings do |t|
      t.bigint :room_id, null: false
      t.bigint :started_by_id, null: false
      t.string :egress_id, null: false
      t.integer :status, default: 0, null: false
      t.string :filepath, null: false
      t.string :filename
      t.string :location
      t.bigint :duration_ms
      t.bigint :size_bytes
      t.datetime :started_at, null: false
      t.datetime :ended_at
      t.timestamps

      t.index :egress_id, unique: true
      t.index %i[room_id started_at]
    end
  end
end
