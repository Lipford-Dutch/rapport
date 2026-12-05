class MessageTemplate < ApplicationRecord
  KINDS = %w[email message call note].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_-]*\z/

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :kind, with: ->(v) { v.to_s.strip.downcase }
  normalizes :pack_name, with: ->(v) { v.to_s.strip.downcase.presence }

  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
  validates_length_when_changed :key, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :pack_name, maximum: SHORT_TEXT_MAX
  validates :kind, inclusion: { in: KINDS }
  validates :body, presence: true
  validates_length_when_changed :body, maximum: LONG_TEXT_MAX

  scope :ordered, -> { order(:kind, :name, :id) }
end
