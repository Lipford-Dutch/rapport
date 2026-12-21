module Rapport
  module Mcp
    # Builds tool descriptions and JSON Schema fragments at server start from
    # the installed custom field definitions and pipeline stages.
    module SchemaBuilder
      module_function

      def custom_fields_schema
        properties = {}
        CustomField.active.ordered.group_by(&:key).each do |key, fields|
          properties[key] = if fields.size == 1
            field_schema(fields.first)
          else
            {
              anyOf: fields.map { |f| field_schema(f) },
              description: fields.map { |f| field_description(f) }.join(" / ")
            }
          end
        end

        {
          type: "object",
          description: "Custom field values keyed by field key.",
          properties: properties,
          additionalProperties: true
        }
      end

      # The standard attributes `fields` takes, by record type.
      def standard_fields_summary(mode)
        lines = Records::Attributes::ALLOWED.keys.map do |type|
          keys = Records::Attributes.settable_keys(type, mode) - %w[custom tags]
          "#{type}: #{keys.map { |key| key.end_with?("_on") ? "#{key} (YYYY-MM-DD)" : (key == "due_time" ? "#{key} (HH:MM)" : key) }.join(', ')}"
        end
        lines.join("; ")
      end

      def field_schema(field)
        prop = case field.field_type
        when "number", "currency"
          { type: "number" }
        when "date"
          { type: "string", format: "date" }
        when "select"
          { type: "string", enum: Array(field.options) }
        when "multi_select"
          { type: "array", items: { type: "string", enum: Array(field.options) }, uniqueItems: true }
        when "checkbox"
          { type: "boolean" }
        when "url"
          { type: "string", format: "uri" }
        when "email"
          { type: "string", format: "email" }
        else
          { type: "string" }
        end

        prop[:description] = field_description(field)
        prop
      end

      def field_description(field)
        qualifiers = [ field.record_type ]
        qualifiers << "group: #{field.group_name}" if field.group_name.present?
        qualifiers << "required" if field.required?
        qualifiers << field.type_label.downcase unless %w[text number date select].include?(field.field_type)
        "#{field.label} (#{qualifiers.join(', ')})"
      end

      def custom_fields_summary
        by_type = CustomField.active.ordered.group_by(&:record_type)
        return "No custom fields are currently configured." if by_type.empty?

        lines = [ "Installed custom fields:" ]
        CustomField::RECORD_TYPES.each do |record_type|
          fields = by_type[record_type]
          next if fields.blank?

          details = fields.map { |f| format_field(f) }.join("; ")
          lines << "- #{record_type}: #{details}"
        end
        lines.join("\n")
      end

      # Active pipelines, primary first; a deal moves only within its own pipeline.
      def stages_summary
        pipelines = Pipeline.active.includes(:stages).ordered.to_a
        return "No pipelines configured." if pipelines.empty?

        pipelines.each_with_index.map do |pipeline, index|
          stage_list = pipeline.stages.map { |s| "#{s.key} (#{s.name}#{", hidden" if s.hidden?})" }.join(", ")
          "#{pipeline.name} [#{pipeline.key}]#{' (primary)' if index.zero?}: #{stage_list}"
        end.join("\n")
      end

      def format_field(field)
        parts = [ "#{field.key} (#{field.label}, #{field.field_type}" ]
        parts << "options: #{Array(field.options).join('|')}" if field.choices? && field.options.present?
        parts << "required" if field.required?
        "#{parts.join(', ')})"
      end
    end
  end
end
