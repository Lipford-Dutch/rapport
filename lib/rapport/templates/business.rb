module Rapport
  module Templates
    # The business name and phone that templates write as {{business.name}}
    # and {{business.phone}}, set in Settings > General and stored as
    # WorkspaceSetting rows. They are for templates only: page titles and the
    # sidebar do not read them.
    module Business
      KEYS = { name: "business_name", phone: "business_phone" }.freeze
      NAME_MAX = ApplicationRecord::SHORT_TEXT_MAX
      PHONE_MAX = HasCustomFields::PHONE_MAX

      module_function

      def name = WorkspaceSetting.get(KEYS[:name])

      def phone = WorkspaceSetting.get(KEYS[:phone])

      # The problems with a name and phone as typed, as sentences; empty when fine.
      def errors_for(name:, phone:)
        errors = []
        errors << "Business name is too long (#{NAME_MAX} characters at most)." if name.to_s.strip.length > NAME_MAX
        phone = phone.to_s.strip
        if phone.length > PHONE_MAX || (phone.present? && !HasCustomFields::PHONE_FORMAT.match?(phone))
          errors << "Business phone must be a phone number, such as 555-0100."
        end
        errors
      end

      # Stores both values (blank clears one). Returns the problems, if any,
      # and stores nothing then.
      def update(name:, phone:)
        errors = errors_for(name: name, phone: phone)
        return errors if errors.any?

        WorkspaceSetting.transaction do
          WorkspaceSetting.set(KEYS[:name], name.to_s.strip.presence)
          WorkspaceSetting.set(KEYS[:phone], phone.to_s.strip.presence)
        end
        []
      end
    end
  end
end
