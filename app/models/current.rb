class Current < ActiveSupport::CurrentAttributes
  attribute :session, :custom_fields_cache
  delegate :user, to: :session, allow_nil: true

  def self.custom_fields_for(record_type)
    self.custom_fields_cache ||= {}
    self.custom_fields_cache[record_type.to_s] ||= CustomField.for_record_type(record_type).ordered.to_a
  end

  def self.clear_custom_fields_cache
    self.custom_fields_cache = nil
  end
end
