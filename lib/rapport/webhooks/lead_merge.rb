module Rapport
  module Webhooks
    # Decides what an inbound lead may change on a contact or company it
    # matched, by the webhook's "when the contact already exists" setting (an
    # open deal it matched is only ever compared, with "never"):
    #   never     - change nothing
    #   blanks    - fill empty fields and add new tags only
    #   overwrite - replace every submitted field (the behaviour before v0.3)
    # Every submitted value that differs from the record is reported so the
    # processor can keep it on the timeline.
    class LeadMerge
      POLICIES = %w[never blanks overwrite].freeze
      FIELDS = {
        "contact" => %w[first_name last_name email phone title notes company_id],
        "company" => %w[name website phone address notes],
        "deal" => %w[name value expected_close_on]
      }.freeze
      VALUE_LIMIT = 500

      Difference = Data.define(:label, :submitted, :stored, :applied)

      attr_reader :changes, :differences

      def initialize(record, attrs, policy:)
        @record = record
        @attrs = attrs
        @policy = POLICIES.include?(policy.to_s) ? policy.to_s : "blanks"
        @changes = {}
        @differences = []
        compare_fields
        compare_custom
        compare_tags
      end

      def changed?
        @changes.any?
      end

      private
        def kind
          @record.class.name.downcase
        end

        def compare_fields
          FIELDS.fetch(kind).each do |field|
            next unless @attrs.key?(field)

            submitted = @attrs[field]
            stored = @record.public_send(field)
            next if same?(field, submitted, stored)

            apply = @policy == "overwrite" || (@policy == "blanks" && stored.blank?)
            @changes[field] = submitted if apply
            note(field.humanize, display(field, submitted), display(field, stored), apply)
          end
        end

        def compare_custom
          custom = @attrs["custom"]
          return unless custom.is_a?(Hash)

          stored_values = @record.custom_values_hash
          custom.each do |key, submitted|
            stored = stored_values[key.to_s]
            next if submitted.to_s.strip == stored.to_s.strip

            apply = @policy == "overwrite" || (@policy == "blanks" && stored.blank?)
            (@changes["custom"] ||= {})[key] = submitted if apply
            note(key.to_s.humanize, submitted, stored, apply)
          end
        end

        def compare_tags
          submitted = Array(@attrs["tags"])
          return if submitted.empty?

          stored = @record.tag_names
          missing = submitted - stored
          case @policy
          when "overwrite"
            @changes["tags"] = submitted if submitted.sort != stored.sort
          when "blanks"
            @changes["tags"] = stored + missing if missing.any?
          end
          note("Tags", missing.join(", "), nil, false) if missing.any? && @policy == "never"
        end

        def same?(field, submitted, stored)
          return submitted.to_i == stored.to_i if field == "company_id" && stored.present?
          return submitted.to_s.strip.casecmp?(stored.to_s.strip) if field == "email"
          return BigDecimal(submitted.to_s, exception: false) == stored if field == "value"

          submitted.to_s.strip == stored.to_s.strip
        end

        def display(field, value)
          return nil if value.blank?
          return Company.find_by(id: value)&.name || "##{value}" if field == "company_id"
          return format("%.2f", value) if value.is_a?(BigDecimal)

          value
        end

        # Values filled into a blank field show on the record itself; only
        # replaced or refused values need a line on the timeline.
        def note(label, submitted, stored, applied)
          return if applied && stored.blank?

          @differences << Difference.new(
            label: label,
            submitted: submitted.to_s.truncate(VALUE_LIMIT),
            stored: stored.to_s.truncate(VALUE_LIMIT).presence,
            applied: applied
          )
        end
    end
  end
end
