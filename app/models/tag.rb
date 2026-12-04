class Tag < ApplicationRecord
  has_many :taggings, dependent: :destroy

  normalizes :name, with: ->(v) { normalize_name(v) }

  validates :name, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 64 }

  scope :ordered, -> { order(:name) }

  def self.normalize_name(value)
    value.to_s.strip.sub(/\A#+/, "").strip.downcase.gsub(/\s+/, " ")
  end
end
