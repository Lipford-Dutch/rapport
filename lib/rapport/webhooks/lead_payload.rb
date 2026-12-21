module Rapport
  module Webhooks
    # Reads the fields of an untrusted inbound lead payload into record
    # attributes. An external_id is never read: a public form must not be able
    # to name which record it lands on.
    module LeadPayload
      MESSAGE_KEYS = %w[message note comments body].freeze

      module_function

      def company_attrs(payload)
        hash = if payload["company"].is_a?(Hash)
          payload["company"]
        else
          name = payload["company"].is_a?(String) ? payload["company"] : payload["company_name"]
          { "name" => name, "website" => payload["company_website"] }
        end
        attrs = text_fields(hash, %w[name website phone address notes])
        return nil if attrs["name"].blank?

        attrs["custom"] = hash["custom"] if hash["custom"].is_a?(Hash) && hash["custom"].any?
        attrs
      end

      # Returns [attrs, derived_name] where derived_name says the first name
      # was made up from the email address.
      def contact_attrs(src, company_id:)
        first_name = text(src["first_name"])
        last_name = text(src["last_name"])
        if first_name.nil? && (full = text(src["name"]))
          first_name, rest = full.split(/\s+/, 2)
          last_name ||= rest
        end
        email = text(src["email"])
        derived = first_name.nil? && email.present?
        first_name = email.split("@", 2).first.to_s.tr("._+-", " ").strip.presence if derived
        raise Rapport::Records::ValidationError.new("Lead payload must include first_name, name, or email") if first_name.blank?

        attrs = text_fields(src, %w[phone title notes]).merge(
          "first_name" => first_name, "last_name" => last_name, "email" => email, "company_id" => company_id
        ).compact
        attrs["custom"] = src["custom"] if src["custom"].is_a?(Hash) && src["custom"].any?
        [ attrs, derived ]
      end

      def deal_attrs(payload, deal_hash, default_name:)
        {
          "name" => text(deal_hash["name"]) || text(payload["deal_name"]) || default_name,
          "value" => deal_hash["value"] || payload["deal_value"] || 0,
          "expected_close_on" => text(deal_hash["expected_close_on"]) || text(payload["expected_close_on"]),
          "custom" => (deal_hash["custom"] if deal_hash["custom"].is_a?(Hash) && deal_hash["custom"].any?)
        }.compact
      end

      def message(payload)
        found = MESSAGE_KEYS.lazy.map { |key| text(payload[key]) }.find(&:itself)
        found || (src = text(payload["source"])) && "Inbound lead from #{src}"
      end

      def entry_body(message, differences)
        lines = differences.map do |d|
          kept = d.applied ? "was" : "kept"
          d.stored ? "- #{d.label}: #{d.submitted} (#{kept}: #{d.stored})" : "- #{d.label}: #{d.submitted} (not saved)"
        end
        parts = [ message ]
        parts << "Submitted values that differ from the record:\n#{lines.join("\n")}" if lines.any?
        parts.compact.join("\n\n")
      end

      def text_fields(hash, keys)
        keys.each_with_object({}) { |key, out| (value = text(hash[key])) && out[key] = value }
      end

      def text(value)
        value.is_a?(String) || value.is_a?(Numeric) ? value.to_s.strip.presence : nil
      end
    end
  end
end
