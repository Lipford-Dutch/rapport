module Rapport
  module Views
    # Relative filter values: @me (the signed-in or acting member, on the owner
    # field) and @today (today in the app's zone, on any date field), with an
    # optional day offset: @today-3 is three days ago, @today+7 a week ahead.
    module Tokens
      ME = "@me".freeze
      TODAY = "@today".freeze
      TODAY_FORMAT = /\A@today(?:([+-])(\d{1,4}))?\z/
      ME_OPS = %w[eq not_eq].freeze
      TODAY_OPS = %w[eq lt gt].freeze
      NO_USER_NOTE = "@me matches nothing: there is no signed-in or acting member".freeze

      module_function

      def me?(value) = value.to_s.strip == ME
      def today?(value) = TODAY_FORMAT.match?(value.to_s.strip)

      # A @today value that looks like an offset but is malformed (@today-x, @today3).
      def malformed_today?(value)
        str = value.to_s.strip
        str.start_with?(TODAY) && !today?(str)
      end

      # Days from today a @today token names: 0, -3 or 7.
      def offset(value)
        match = TODAY_FORMAT.match(value.to_s.strip)
        return 0 unless match && match[1]

        days = match[2].to_i
        match[1] == "-" ? -days : days
      end

      # The date a @today token names.
      def date(value)
        today + offset(value)
      end

      # "today", "3 days ago", "in 7 days".
      def phrase(value)
        days = offset(value)
        if days.zero? then "today"
        elsif days.negative? then "#{days.abs} #{days.abs == 1 ? 'day' : 'days'} ago"
        else "in #{days} #{days == 1 ? 'day' : 'days'}"
        end
      end

      # A message when a token is used where it cannot work, else nil.
      # custom_type answers a custom field's type by key (pack fields not yet installed).
      def error(record_type, field, op, value, custom_type: nil)
        if me?(value)
          return "#{ME} works only on the owner field" unless owner_field?(record_type, field)
          return "#{ME} works only with is or is not" unless ME_OPS.include?(op)
        elsif malformed_today?(value)
          return "#{value.to_s.strip} is not a date token: use #{TODAY}, #{TODAY}-3 or #{TODAY}+7"
        elsif today?(value)
          return "#{TODAY} works only on date fields" unless date_field?(record_type, field, custom_type)
          return "#{TODAY} works only with is, is less than or is greater than" unless TODAY_OPS.include?(op)
        end
        nil
      end

      def owner_field?(record_type, field)
        Query::CORE_FILTER_FIELDS.dig(record_type.to_s, field.to_s, :assoc) == :owner
      end

      def date_field?(record_type, field, custom_type = nil)
        if (key = Query.extract_custom_key(field))
          type = custom_type&.call(key) || CustomField.find_cached(record_type.to_s, key)&.field_type
          type == "date"
        else
          Query::CORE_FILTER_FIELDS.dig(record_type.to_s, field.to_s, :type).in?(%i[date datetime])
        end
      end

      def today
        Time.zone.today
      end
    end
  end
end
