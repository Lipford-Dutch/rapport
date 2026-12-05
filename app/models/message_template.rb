class MessageTemplate < ApplicationRecord
  KINDS = %w[email message call note].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_-]*\z/

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :kind, with: ->(v) { v.to_s.strip.downcase }
  normalizes :pack_name, with: ->(v) { v.to_s.strip.downcase.presence }

  validates :key, presence: true, uniqueness: true, length: { maximum: SHORT_TEXT_MAX }, format: { with: KEY_FORMAT }
  validates :name, presence: true, length: { maximum: SHORT_TEXT_MAX }
  validates :pack_name, length: { maximum: SHORT_TEXT_MAX }, allow_nil: true
  validates :kind, inclusion: { in: KINDS }
  validates :body, presence: true, length: { maximum: LONG_TEXT_MAX }

  scope :ordered, -> { order(:kind, :name, :id) }
end
