# frozen_string_literal: true

module LivePro
  class InlineOneboxHandler
    def self.handle(url, route)
      return unless room = LivePro::OneboxHandler.oneboxable_room(route)

      # Inline oneboxes carry text only, so live-pro-onebox.scss draws the room
      # icon from this class. It must stay a single class: the composer
      # preview applies it with classList.add, which rejects spaces.
      {
        url: url,
        title: I18n.t("live_pro.onebox.inline_to_room", room_name: room.name),
        css_class: room.stage? ? "live-pro-inline-onebox-stage" : "live-pro-inline-onebox-room",
      }
    end
  end
end
