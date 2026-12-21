module Rapport
  module Views
    # Whether a filter's value can be compared with its field: a number for a
    # number field, a date for a date field. A value that cannot makes the
    # filter match nothing, with a note saying which filter and why.
    module FilterValues
      COMPARING_OPS = %w[eq not_eq gt lt].freeze
      NUMBER_FORMAT = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)\z/
      DATETIME_TAIL = /\A(?:[ T]\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?\z/
      NOT_A_NUMBER = "is not a number".freeze
      NOT_A_DATE = "is not a date (use YYYY-MM-DD)".freeze

      module_function

      # "abc is not a number" when the value cannot be compared, else nil.
      # kind: :number, :date or :datetime; anything else compares as text.
      def problem(kind, op, value)
        return unless COMPARING_OPS.include?(op)

        reason =
          case kind
          when :number then NOT_A_NUMBER unless number(value)
          when :date then NOT_A_DATE unless date(value)
          when :datetime then NOT_A_DATE unless datetime?(value)
          end
        "#{value.to_s.strip} #{reason}" if reason
      end

      # The kind of value a custom field compares with.
      def custom_kind(field)
        case field.field_type
        when "number", "currency" then :custom_number
        when "date" then :date
        end
      end

      # A custom field's value: numbers as the model stores them.
      def custom_problem(model, field, op, value)
        kind = custom_kind(field)
        return problem(kind, op, value) unless kind == :custom_number
        return unless COMPARING_OPS.include?(op)

        "#{value.to_s.strip} #{NOT_A_NUMBER}" unless model.normalize_custom_query_value(field, value.to_s).is_a?(Numeric)
      end

      # 1200, 1,200 or -3.5 as a BigDecimal; nil for anything else.
      def number(value)
        str = value.to_s.strip.delete(",")
        BigDecimal(str) if NUMBER_FORMAT.match?(str)
      end

      def date(value)
        Date.iso8601(value.to_s.strip) if HasCustomFields::ISO_DATE_FORMAT.match?(value.to_s.strip)
      rescue Date::Error
        nil
      end

      # A day, or a day and a time: 2026-01-31 or 2026-01-31 09:30.
      def datetime?(value)
        str = value.to_s.strip
        date(str.first(10)).present? && DATETIME_TAIL.match?(str[10..].to_s)
      end
    end
  end
end
