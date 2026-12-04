module Rapport
  module Views
    # Relative filter values: @me (the signed-in or acting member, on the owner
    # field) and @today (today in the app's zone, on any date field).
    module Tokens
      ME = "@me".freeze
      TODAY = "@today".freeze
      ME_OPS = %w[eq not_eq].freeze
      TODAY_OPS = %w[eq lt gt].freeze
      NO_USER_NOTE = "@me matches nothing: there is no signed-in or acting member".freeze

      module_function

      def me?(value) = value.to_s.strip == ME
      def today?(value) = value.to_s.strip == TODAY

      # A message when a token is used where it cannot work, else nil.
      # custom_type answers a custom field's type by key (pack fields not yet installed).
      def error(record_type, field, op, value, custom_type: nil)
        if me?(value)
          return "#{ME} works only on the owner field" unless owner_field?(record_type, field)
          return "#{ME} works only with is or is not" unless ME_OPS.include?(op)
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
          Query::CORE_FILTER_FIELDS.dig(record_type.to_s, field.to_s, :type) == :datetime
        end
      end

      def today
        Time.zone.today
      end
    end
  end
end
