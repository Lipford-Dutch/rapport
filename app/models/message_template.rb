class MessageTemplate < ApplicationRecord
  KINDS = %w[email message call note].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_-]*\z/

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :kind, with: ->(v) { v.to_s.strip.downcase }
  normalizes :pack_name, with: ->(v) { v.to_s.strip.downcase.presence }

  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
  validates :name, presence: true
  validates :kind, inclusion: { in: KINDS }
  validates :body, presence: true

  scope :ordered, -> { order(:kind, :name, :id) }
end
