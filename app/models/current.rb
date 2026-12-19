class Current < ActiveSupport::CurrentAttributes
  attribute :session, :api_token, :agent_name, :custom_fields_cache, :saved_views_cache

  def user
    session&.user || api_token&.user
  end

  def self.custom_fields_for(record_type)
    self.custom_fields_cache ||= {}
    self.custom_fields_cache[record_type.to_s] ||= CustomField.for_record_type(record_type).ordered.to_a
  end

  def self.clear_custom_fields_cache
    self.custom_fields_cache = nil
  end

  def self.saved_views
    self.saved_views_cache ||= {}
    self.saved_views_cache[user&.id] ||= SavedView.visible_to(user).ordered.to_a
  end

  def self.saved_views_for(record_type)
    saved_views.select { |v| v.record_type == record_type.to_s }
  end
end
