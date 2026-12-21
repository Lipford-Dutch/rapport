module Rapport
  module Link
    # POST /api/link/v1/previews as the responder (SPEC §7). A connection sees
    # a Rapport record only when that record is linked to that connection;
    # anything else, including a record that does not exist or a URL on
    # another origin, is preview: null, and the cases cannot be told apart.
    # Previews are plain text: title, status, company name, time. Never deal
    # value, notes, emails, phone numbers or people.
    module Previews
      PATHS = { "deals" => "Deal", "companies" => "Company", "contacts" => "Contact" }.freeze
      TYPES = { "deal" => "Deal", "company" => "Company", "contact" => "Contact" }.freeze

      module_function

      def respond(connection, document)
        if document.is_a?(Hash) && document.key?("protocol") && document["protocol"] != PROTOCOL
          raise Error.new("protocol_unsupported", "This install speaks link/v1 only.")
        end
        unless document.is_a?(Hash) && Contract.valid?("previews-request", document)
          raise Error.new("invalid_request", "The request does not match the link/v1 previews-request schema (1 to 25 refs).")
        end

        {
          protocol: PROTOCOL,
          cache_seconds: DEFAULT_CACHE_SECONDS,
          previews: document["refs"].map { |ref| { ref: ref, preview: preview_for(connection, ref) } }
        }
      end

      def preview_for(connection, ref)
        record = resolve(connection, ref)
        return nil unless record && visible?(connection, record)

        build(connection, record)
      end

      def resolve(connection, ref)
        if ref.key?("url")
          url = ref["url"].to_s
          return nil unless Origin.same?(url, connection.local_origin)

          match = url.delete_prefix(connection.local_origin).match(%r{\A/(deals|companies|contacts)/([1-9][0-9]{0,17})\z})
          return nil unless match

          PATHS.fetch(match[1]).constantize.find_by(id: match[2].to_i)
        else
          klass = TYPES[ref["type"].to_s]
          return nil unless klass && ref["id"].to_s.match?(/\A[1-9][0-9]{0,17}\z/)

          klass.constantize.find_by(id: ref["id"].to_i)
        end
      end

      # Only accepted links on this very connection. Pending peer-initiated
      # links and contacts are never shared, and answer preview: null.
      def visible?(connection, record)
        LinkedRecord.accepted.exists?(link_connection_id: connection.id, subject_type: record.class.name, subject_id: record.id)
      end

      def build(connection, record)
        path = Rails.application.routes.url_helpers.polymorphic_path(record)
        preview = {
          type: record.class.name.downcase,
          id: record.id.to_s,
          url: "#{connection.local_origin}#{path}",
          title: text(record.respond_to?(:name) ? record.name : record.to_s, 200)
        }
        status = status_for(record)
        preview[:status] = text(status, 40) if status
        subtitle = record.is_a?(Deal) ? record.company&.name : nil
        preview[:subtitle] = text(subtitle, 200) if subtitle.present?
        preview[:updated_at] = record.updated_at.utc.iso8601
        preview
      end

      def status_for(record)
        return "Archived" if record.respond_to?(:archived?) && record.archived?
        return nil unless record.is_a?(Deal)

        case record.status
        when "won" then "Won"
        when "lost" then "Lost"
        else record.stage&.name.presence || "Open"
        end
      end

      def text(value, limit)
        value.to_s.gsub(/[[:cntrl:]]/, " ").squish.truncate(limit)
      end
    end
  end
end
