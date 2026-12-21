module Rapport
  module Templates
    # A custom field's value as plain text, written the way the record page
    # shows it: dates as "Mar 1, 2027", currency in the workspace currency,
    # a checkbox as Yes or No, a multi-select as a comma-separated list.
    # Returns nil when the field is empty.
    module CustomValue
      module_function

      def text(record, field)
        value = record.custom_value(field.key, field: field)
        return nil if value.nil? || value.to_s.strip.empty?

        case field.field_type
        when "date" then value.is_a?(Date) ? value.strftime("%b %-d, %Y") : value.to_s
        when "currency" then value.is_a?(Numeric) ? Rapport::Money.format(value) : value.to_s
        when "checkbox" then { true => "Yes", false => "No" }.fetch(value, value.to_s)
        when "multi_select" then Array(value).join(", ")
        else value.to_s
        end
      end
    end
  end
end
