module HasCustomFields
  extend ActiveSupport::Concern

  NUMERIC_FORMAT = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)\z/
  ISO_DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  included do
    validate :validate_and_normalize_custom_values

    scope :where_custom, ->(key, value) {
      field = active_custom_field(key)
      next none unless field

      normalized = normalize_custom_query_value(field, value)
      where("json_extract(#{quoted_table_name}.custom_values, ?) = ?", "$.#{field.key}", normalized)
    }

    scope :order_by_custom, ->(key, direction = "asc") {
      field = active_custom_field(key)
      next all unless field

      dir = direction.to_s.downcase == "desc" ? "DESC" : "ASC"
      path = connection.quote("$.#{field.key}")
      expr = "json_extract(#{quoted_table_name}.custom_values, #{path})"
      order(Arel.sql("#{expr} IS NULL, #{expr} #{dir}, #{quoted_table_name}.id ASC"))
    }
  end

  class_methods do
    def active_custom_fields
      CustomField.active_for(name)
    end

    def active_custom_field(key)
      key_str = key.to_s
      return nil unless CustomField::KEY_FORMAT.match?(key_str)

      active_custom_fields.find { |f| f.key == key_str }
    end

    def active_custom_field_keys
      active_custom_fields.map(&:key)
    end

    def custom_sort_key(column)
      col = column.to_s
      return nil unless col.start_with?("custom:")

      key = col.delete_prefix("custom:")
      active_custom_field(key)&.key
    end

    def human_attribute_name(attr, options = {})
      attr_name = attr.to_s
      if attr_name.start_with?("custom_")
        key = attr_name.delete_prefix("custom_")
        field = CustomField.find_cached(name, key)
        return field.label if field
      end
      super
    end

    def normalize_custom_query_value(field, value)
      return value unless field.field_type == "number" && value.is_a?(String)
      return value unless NUMERIC_FORMAT.match?(value.strip)

      value.include?(".") ? value.to_f : value.to_i
    end
  end

  def custom_values=(incoming)
    @non_finite_custom_values = {}
    if incoming.is_a?(Hash)
      previous = custom_values.is_a?(Hash) ? custom_values.stringify_keys : {}
      sanitized = {}
      incoming.each do |raw_key, value|
        key = raw_key.to_s
        if non_finite_number?(value)
          @non_finite_custom_values[key] = value
          sanitized[key] = previous[key] if previous.key?(key)
        else
          sanitized[key] = value
        end
      end
      super(sanitized)
    else
      super
    end
  end

  def custom_values_hash
    custom_values.is_a?(Hash) ? custom_values.stringify_keys : {}
  end

  def custom_fields=(incoming)
    return unless incoming.respond_to?(:to_h)

    allowed = self.class.active_custom_field_keys
    updated = custom_values_hash.dup

    incoming.to_h.stringify_keys.each do |key, value|
      next unless allowed.include?(key)

      if value.nil? || (value.is_a?(String) && value.strip.empty?)
        updated.delete(key)
      else
        updated[key] = value
      end
    end

    self.custom_values = updated
  end

  def raw_custom_value(key)
    custom_values_hash[key.to_s]
  end

  def custom_value(key, field: nil)
    raw = raw_custom_value(key)
    return nil if raw.nil? || (raw.is_a?(String) && raw.strip.empty?)

    definition = field || CustomField.find_cached(self.class.name, key)
    return raw unless definition

    case definition.field_type
    when "date"
      raw.is_a?(Date) ? raw : Date.iso8601(raw.to_s)
    when "number"
      raw.is_a?(Numeric) ? raw : (NUMERIC_FORMAT.match?(raw.to_s.strip) ? parse_numeric(raw.to_s.strip) : raw)
    else
      raw.to_s
    end
  rescue Date::Error
    raw
  end

  def sorted_custom_values
    custom_values_hash.sort.to_h
  end

  def read_attribute_for_validation(attr)
    attr_name = attr.to_s
    return raw_custom_value(attr_name.delete_prefix("custom_")) if attr_name.start_with?("custom_")

    super
  end

  private
    def validate_and_normalize_custom_values
      values = custom_values_hash.dup
      previous = custom_values_was.is_a?(Hash) ? custom_values_was.stringify_keys : {}
      changed = false

      self.class.active_custom_fields.each do |field|
        if @non_finite_custom_values&.key?(field.key)
          _normalized, error = coerce_custom_value(field, @non_finite_custom_values[field.key])
          errors.add(:"custom_#{field.key}", error || "must be a number")
          next
        end

        raw = values[field.key]
        raw_blank = custom_value_blank?(raw)

        if persisted?
          prev = previous[field.key]
          prev_blank = custom_value_blank?(prev)
          next if raw_blank && prev_blank
          next if !raw_blank && !prev_blank && raw == prev
        end

        if raw_blank
          if values.key?(field.key)
            values.delete(field.key)
            changed = true
          end
          errors.add(:"custom_#{field.key}", :blank) if field.required?
          next
        end

        normalized, error = coerce_custom_value(field, raw)
        if error
          errors.add(:"custom_#{field.key}", error)
        elsif normalized != raw
          values[field.key] = normalized
          changed = true
        end
      end

      return unless changed || !custom_values.is_a?(Hash)

      # The setter starts a fresh record of refused values; keep this one, or
      # a second validation (validate, then save) would forget the refusal.
      refused = @non_finite_custom_values
      self.custom_values = values
      @non_finite_custom_values = refused
    end

    def custom_value_blank?(value)
      value.nil? || (value.is_a?(String) && value.strip.empty?)
    end

    def coerce_custom_value(field, raw)
      case field.field_type
      when "text"
        coerce_text(raw)
      when "number"
        coerce_number(raw)
      when "date"
        coerce_date(raw)
      when "select"
        coerce_select(field, raw)
      else
        [ raw, nil ]
      end
    end

    def coerce_text(raw)
      return [ nil, "must be text" ] unless raw.is_a?(String) || (raw.is_a?(Numeric) && !non_finite_number?(raw))

      text = raw.to_s.strip
      if text.length > ApplicationRecord::LONG_TEXT_MAX
        return [ nil, "is too long (maximum is #{ApplicationRecord::LONG_TEXT_MAX} characters)" ]
      end

      [ text, nil ]
    end

    def coerce_number(raw)
      if raw.is_a?(Integer)
        storable_number(raw)
      elsif raw.is_a?(Float)
        raw.finite? ? [ raw, nil ] : [ nil, "must be a number" ]
      elsif raw.is_a?(BigDecimal)
        raw.finite? ? storable_number(raw.frac.zero? ? raw.to_i : raw.to_f) : [ nil, "must be a number" ]
      elsif raw.is_a?(String) && NUMERIC_FORMAT.match?(raw.strip)
        storable_number(parse_numeric(raw.strip))
      else
        [ nil, "must be a number" ]
      end
    end

    def coerce_date(raw)
      if raw.is_a?(Date) || raw.is_a?(Time)
        [ raw.to_date.iso8601, nil ]
      elsif raw.is_a?(String) && ISO_DATE_FORMAT.match?(raw.strip)
        [ Date.iso8601(raw.strip).iso8601, nil ]
      else
        [ nil, "must be a valid date (YYYY-MM-DD)" ]
      end
    rescue Date::Error
      [ nil, "must be a valid date (YYYY-MM-DD)" ]
    end

    def coerce_select(field, raw)
      str = raw.to_s.strip
      if Array(field.options).include?(str)
        [ str, nil ]
      else
        [ nil, "is not included in the list" ]
      end
    end

    # SQLite holds a whole number in signed 64 bits and anything else as a float.
    MIN_WHOLE_NUMBER = -(2**63)
    MAX_WHOLE_NUMBER = (2**63) - 1

    def storable_number(number)
      fits = number.is_a?(Float) ? number.finite? : number.between?(MIN_WHOLE_NUMBER, MAX_WHOLE_NUMBER)
      fits ? [ number, nil ] : [ nil, "is too large" ]
    end

    def non_finite_number?(value)
      (value.is_a?(Float) || value.is_a?(BigDecimal)) && !value.finite?
    end

    def parse_numeric(str)
      str.include?(".") ? str.to_f : str.to_i
    end
end
