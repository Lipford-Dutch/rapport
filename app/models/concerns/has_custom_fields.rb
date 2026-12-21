module HasCustomFields
  extend ActiveSupport::Concern

  NUMERIC_FORMAT = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)\z/
  ISO_DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/
  # A currency amount as typed: an optional sign and $, thousands commas, cents.
  CURRENCY_FORMAT = /\A([+-])?\s*\$?\s*(\d{1,3}(?:,\d{3})+|\d*)(\.\d+)?\z/
  # Digits with the usual separators, a leading + and an optional extension.
  PHONE_FORMAT = /\A\+?[0-9().\-\s\/]+(?:\s*(?:x|ext\.?|extension)\s*\d{1,6})?\z/i
  PHONE_MAX = 50
  URL_MAX = 2_000
  TRUE_WORDS = %w[true yes y 1 on x checked].freeze
  FALSE_WORDS = %w[false no n 0 off unchecked].freeze

  included do
    validate :validate_and_normalize_custom_values

    scope :where_custom, ->(key, value) {
      field = active_custom_field(key)
      next none unless field

      if field.multi_select?
        # One of the chosen options, whatever the case.
        where("EXISTS (SELECT 1 FROM json_each(#{quoted_table_name}.custom_values, ?) AS chosen WHERE LOWER(chosen.value) = ?)",
          "$.#{field.key}", value.to_s.strip.downcase)
      else
        normalized = normalize_custom_query_value(field, value)
        where("json_extract(#{quoted_table_name}.custom_values, ?) = ?", "$.#{field.key}", normalized)
      end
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

    # What a form may send under custom_fields: a list for a multi-select.
    def permitted_custom_field_params
      active_custom_fields.map { |f| f.multi_select? ? { f.key => [] } : f.key }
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

    # A filter value as it is stored: a number for a number or currency field,
    # "true" or "false" for a checkbox.
    def normalize_custom_query_value(field, value)
      case field.field_type
      when "checkbox"
        word = value.to_s.strip.downcase
        return "true" if TRUE_WORDS.include?(word)
        return "false" if FALSE_WORDS.include?(word)

        value
      when "number", "currency"
        return value unless value.is_a?(String)

        str = field.field_type == "currency" ? value.strip.delete(",").sub(/\A([+-]?)\s*\$/, "\\1") : value.strip
        return value unless NUMERIC_FORMAT.match?(str)

        str.include?(".") ? str.to_f : str.to_i
      else
        value
      end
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
    return unless incoming.is_a?(Hash) || incoming.is_a?(ActionController::Parameters)

    allowed = self.class.active_custom_field_keys
    updated = custom_values_hash.dup

    incoming.to_h.stringify_keys.each do |key, value|
      next unless allowed.include?(key)

      value = value.map { |v| v.is_a?(String) ? v.strip : v }.reject { |v| v.nil? || v == "" } if value.is_a?(Array)
      if value.nil? || (value.is_a?(String) && value.strip.empty?) || (value.is_a?(Array) && value.empty?)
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
    when "number", "currency"
      raw.is_a?(Numeric) ? raw : (NUMERIC_FORMAT.match?(raw.to_s.strip) ? parse_numeric(raw.to_s.strip) : raw)
    when "checkbox"
      word = raw.to_s.strip.downcase
      TRUE_WORDS.include?(word) ? true : (FALSE_WORDS.include?(word) ? false : raw.to_s)
    when "multi_select"
      Array(raw).map(&:to_s).reject(&:empty?).presence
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
      value.nil? || (value.is_a?(String) && value.strip.empty?) ||
        (value.is_a?(Array) && value.all? { |v| v.nil? || v.to_s.strip.empty? })
    end

    def coerce_custom_value(field, raw)
      case field.field_type
      when "text"
        coerce_text(raw)
      when "textarea"
        coerce_long_text(raw)
      when "number"
        coerce_number(raw)
      when "currency"
        coerce_currency(raw)
      when "date"
        coerce_date(raw)
      when "select"
        coerce_select(field, raw)
      when "multi_select"
        coerce_multi_select(field, raw)
      when "checkbox"
        coerce_checkbox(raw)
      when "url"
        coerce_url(raw)
      when "email"
        coerce_email(raw)
      when "phone"
        coerce_phone(raw)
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

    # Several lines kept as typed, line endings made plain.
    def coerce_long_text(raw)
      return [ nil, "must be text" ] unless raw.is_a?(String)

      text = raw.gsub(/\r\n?/, "\n").strip
      if text.length > ApplicationRecord::LONG_TEXT_MAX
        return [ nil, "is too long (maximum is #{ApplicationRecord::LONG_TEXT_MAX} characters)" ]
      end

      [ text, nil ]
    end

    # An amount stored as a number rounded to the cent: "$1,234.50" is 1234.5.
    def coerce_currency(raw)
      number =
        if raw.is_a?(String)
          match = CURRENCY_FORMAT.match(raw.strip)
          return [ nil, "must be an amount, like 1234.56" ] unless match && (match[2].present? || match[3].present?)

          "#{match[1]}#{match[2].to_s.delete(',').presence || '0'}#{match[3]}"
        else
          raw
        end
      amount, error = coerce_number(number)
      return [ nil, error == "must be a number" ? "must be an amount, like 1234.56" : error ] if error

      rounded = BigDecimal(amount.to_s).round(2)
      storable_number(rounded.frac.zero? ? rounded.to_i : rounded.to_f)
    end

    # Chosen options in the field's own order and spelling. A string holds them
    # separated by semicolons (as an export writes them) or commas.
    def coerce_multi_select(field, raw)
      options = Array(field.options)
      items =
        case raw
        when Array then raw.map(&:to_s)
        when String then split_choices(raw, options)
        else return [ nil, "must be a list of choices" ]
        end
      items = items.map(&:strip).reject(&:empty?)

      chosen = []
      items.each do |item|
        option = options.find { |o| o.casecmp?(item) }
        return [ nil, "includes #{item}, which is not in the list" ] unless option

        chosen << option
      end
      [ options & chosen, nil ]
    end

    def split_choices(text, options)
      text.split(";").flat_map do |piece|
        options.any? { |o| o.casecmp?(piece.strip) } ? [ piece ] : piece.split(",")
      end
    end

    # Stored as the text "true" or "false".
    def coerce_checkbox(raw)
      return [ raw.to_s, nil ] if raw == true || raw == false

      word = raw.to_s.strip.downcase
      if TRUE_WORDS.include?(word)
        [ "true", nil ]
      elsif FALSE_WORDS.include?(word)
        [ "false", nil ]
      else
        [ nil, "must be yes or no" ]
      end
    end

    def coerce_url(raw)
      return [ nil, "must be a web address" ] unless raw.is_a?(String)

      url = raw.strip
      return [ nil, "is too long (maximum is #{URL_MAX} characters)" ] if url.length > URL_MAX

      uri = URI.parse(url)
      if (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
        [ url, nil ]
      else
        [ nil, "must be a web address starting with http:// or https://" ]
      end
    rescue URI::InvalidURIError
      [ nil, "must be a web address starting with http:// or https://" ]
    end

    def coerce_email(raw)
      email = raw.to_s.strip
      return [ nil, "is too long (maximum is #{ApplicationRecord::SHORT_TEXT_MAX} characters)" ] if email.length > ApplicationRecord::SHORT_TEXT_MAX
      return [ nil, "must be an email address" ] unless raw.is_a?(String) && URI::MailTo::EMAIL_REGEXP.match?(email)

      [ email, nil ]
    end

    def coerce_phone(raw)
      phone = raw.to_s.strip
      valid = (raw.is_a?(String) || raw.is_a?(Integer)) && phone.length <= PHONE_MAX &&
        PHONE_FORMAT.match?(phone) && phone.count("0-9") >= 3
      valid ? [ phone, nil ] : [ nil, "must be a phone number" ]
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
