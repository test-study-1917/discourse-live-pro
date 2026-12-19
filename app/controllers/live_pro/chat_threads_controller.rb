# frozen_string_literal: true

module LivePro
  class ChatThreadsController < ApplicationController
    skip_before_action :check_xhr, only: :export

    # Answers "which live room did this chat thread come from?" for the
    # back-to-room button chat renders in session thread headers. Every miss —
    # unknown thread, not a session thread, invisible channel or room — is the
    # same 404, so the endpoint reveals nothing about what exists.
    def show
      thread, room = room_thread
      result = {
        id: room.id,
        slug: room.slug,
        name: room.name,
        chat_active: LivePro::ChatSession.state(room)[:thread_id] == thread.id,
      }
      result[:can_export] = true if can_export?(thread.channel)
      render json: result
    end

    def room
      channel_id = params[:channel_id].to_i
      raise Discourse::NotFound if guardian.hidden_live_pro_channel_ids.exclude?(channel_id)

      ::Chat::ChannelFetcher.find_with_access_check(channel_id, guardian)
      rooms = LivePro::Room.visible_to(guardian).where(chat_channel_id: channel_id)
      thread_id = params[:thread_id].presence || thread_for_message(channel_id)

      if thread_id
        thread = ::Chat::Thread.find_by(channel_id: channel_id, id: thread_id)
        room_id = thread.custom_fields[LivePro::THREAD_ROOM_ID_FIELD] if thread
        rooms = rooms.where(id: room_id)
      end

      slugs = rooms.limit(2).pluck(:slug)
      render json: { slug: slugs.one? ? slugs.first : nil }
    end

    def export
      thread, room = room_thread
      raise Discourse::InvalidAccess unless can_export?(thread.channel)

      send_data LivePro::ChatThreadExport.csv(thread, room),
                filename: "live-pro-#{room.slug}-#{thread.id}.csv",
                type: "text/csv; charset=utf-8"
    end

    private

    def thread_for_message(channel_id)
      return if params[:message_id].blank?
      ::Chat::Message.where(chat_channel_id: channel_id, id: params[:message_id]).pick(:thread_id)
    end

    def can_export?(channel)
      LivePro::HiddenChatChannels.ids.include?(channel.id) &&
        guardian.live_pro_hidden_chat_manager? && guardian.can_join_chat_channel?(channel)
    end

    def room_thread
      raise Discourse::NotFound unless LivePro::ChatSession.chat_available?

      thread = ::Chat::Thread.find_by(id: params[:id])
      raise Discourse::NotFound if thread.blank?

      # Mirror chat's own thread visibility (Chat::LookupThread): no room info
      # about threads the user couldn't open — invisible channel, threading
      # no longer available, or a deleted starter message (which hides the
      # thread from everyone but channel moderators).
      raise Discourse::NotFound unless guardian.can_preview_chat_channel?(thread.channel)
      raise Discourse::NotFound unless thread.channel.threading_enabled || thread.force
      raise Discourse::NotFound unless original_message_visible?(thread)

      room = LivePro::Room.find_by(id: thread.custom_fields[LivePro::THREAD_ROOM_ID_FIELD].to_i)
      raise Discourse::NotFound if room.blank?

      # A marker pointing at a room that has since been linked to a different
      # channel is stale — the thread is no longer one of the room's session
      # threads.
      raise Discourse::NotFound if room.chat_channel_id != thread.channel_id
      raise Discourse::NotFound unless guardian.can_see_live_pro_room?(room)

      [thread, room]
    end

    def original_message_visible?(thread)
      return false if thread.original_message.blank?
      thread.original_message.deleted_at.blank? ||
        guardian.can_moderate_chat?(thread.channel.chatable)
    end
  end
end
