module Rapport
  module Views
    # Whether a filter's value can be compared with its field: a number for a
    # number field, a date for a date field. A value that cannot makes the
    # filter match nothing, with a note saying which filter and why.
    module FilterValues
      COMPARING_OPS = %w[eq not_eq gt lt].freeze
      EXACT_OPS = %w[eq not_eq].freeze
      NUMBER_FORMAT = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)\z/
      DATETIME_TAIL = /\A(?:[ T]\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?\z/
      NOT_A_NUMBER = "is not a number".freeze
      NOT_A_DATE = "is not a date (use YYYY-MM-DD)".freeze
      NOT_A_CHECKBOX = "must be yes or no".freeze
      NOT_A_STATUS = "must be open, won or lost".freeze
      NOT_A_STAGE = "is not a stage".freeze
      NOT_A_PIPELINE = "is not a pipeline".freeze
      NOT_A_MEMBER = "is not a member".freeze
      NOT_AN_OPTION = "is not one of the options".freeze

      module_function

      # Full check when adding a filter or saving a view. Returns an error
      # message when the field, condition or value cannot work, else nil.
      def validate(record_type, field, op, value, pipeline: nil)
        f = field.to_s.strip
        o = op.to_s.strip
        v = value.to_s.strip
        return "unknown field #{f.inspect}" unless Query.valid_filter_field?(record_type, f)
        return "unknown condition #{o.inspect}" unless SavedView::OPS.include?(o)
        return nil if SavedView::VALUELESS_OPS.include?(o)
        return "enter a value" if v.blank?

        if (token_error = Tokens.error(record_type, f, o, v))
          return token_error
        end
        return nil if Tokens.me?(v) || Tokens.today?(v)

        value_problem(record_type, f, o, v, pipeline: pipeline)
      end

      # Checks a non-token value against its field type. Returns nil when valid.
      def value_problem(record_type, field, op, value, pipeline: nil)
        kind = FieldTypes.kind_for(record_type, field)
        str = value.to_s.strip

        case kind
        when :number
          if (key = Query.extract_custom_key(field))
            cf = CustomField.find_cached(record_type.to_s, key)
            custom_problem(Query.model_for(record_type), cf, op, str) if cf
          else
            problem(:number, op, str)
          end
        when :date
          problem(:date, op, str)
        when :datetime
          problem(:datetime, op, str)
        when :checkbox
          return unless COMPARING_OPS.include?(op)

          word = str.downcase
          "#{str} #{NOT_A_CHECKBOX}" unless HasCustomFields::TRUE_WORDS.include?(word) || HasCustomFields::FALSE_WORDS.include?(word)
        when :status
          return unless EXACT_OPS.include?(op)

          "#{str} #{NOT_A_STATUS}" unless Deal::STATUSES.include?(str.downcase)
        when :stage
          return unless EXACT_OPS.include?(op)

          scope = pipeline ? pipeline.stages : Stage.all
          "#{str} #{NOT_A_STAGE}" unless scope.where("LOWER(key) = ?", str.downcase).exists?
        when :pipeline
          return unless EXACT_OPS.include?(op)

          "#{str} #{NOT_A_PIPELINE}" unless Pipeline.where("LOWER(key) = ?", str.downcase).exists?
        when :member
          return unless EXACT_OPS.include?(op)

          "#{str} #{NOT_A_MEMBER}" unless User.where("LOWER(name) = ?", str.downcase).exists?
        when :select
          return unless EXACT_OPS.include?(op)

          cf = CustomField.find_cached(record_type.to_s, Query.extract_custom_key(field))
          opts = Array(cf&.options)
          if opts.any?
            "#{str} #{NOT_AN_OPTION}" unless opts.any? { |opt| opt.downcase == str.downcase }
          end
        end
      end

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
