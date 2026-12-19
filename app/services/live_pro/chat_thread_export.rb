# frozen_string_literal: true

require "csv"

module LivePro
  class ChatThreadExport
    def self.csv(thread, room)
      CSV.generate(+"\uFEFF") do |csv|
        csv << %w[room sent_at username message attachments]
        thread
          .chat_messages
          .includes(:user, :uploads)
          .each do |message|
            links =
              message.uploads.map do |upload|
                url = UrlHelper.cook_url(upload.url, secure: upload.secure)
                url.start_with?("//") ? "#{Discourse.base_protocol}:#{url}" : url
              end
            row = [
              room.name,
              message.created_at.iso8601,
              message.user&.username,
              message.message,
              links.join("\n"),
            ]
            # Quoting a CSV field alone does not prevent spreadsheet formula evaluation.
            csv << row.map do |value|
              value.to_s.match?(/\A[[:space:]]*[=+@-]/) ? "'#{value}" : value
            end
          end
      end
    end
  end
end
