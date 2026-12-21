# One install-wide value per key, for settings that belong to the workspace
# rather than to a member or to the environment (Rapport::Settings reads those).
# Values are short strings; callers convert.
class WorkspaceSetting < ApplicationRecord
  MAX_KEY_LENGTH = 64
  MAX_VALUE_LENGTH = 2_000

  validates :key, presence: true, uniqueness: true, length: { maximum: MAX_KEY_LENGTH },
    format: { with: /\A[a-z][a-z0-9_]*\z/, message: "must be lowercase letters, digits and underscores" }
  validates :value, length: { maximum: MAX_VALUE_LENGTH }

  # The stored value for a key, or the default when it was never set or is blank.
  def self.get(key, default = nil)
    where(key: key.to_s).pick(:value).presence || default
  end

  # Stores a value (nil or blank clears it). Returns the value as stored.
  def self.set(key, value)
    record = find_or_initialize_by(key: key.to_s)
    record.value = value.nil? ? nil : value.to_s
    record.save!
    record.value
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
