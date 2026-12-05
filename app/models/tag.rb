class Tag < ApplicationRecord
  MAX_NAME_LENGTH = 64

  has_many :taggings, dependent: :destroy

  normalizes :name, with: ->(v) { normalize_name(v) }

  validates :name, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: MAX_NAME_LENGTH }

  scope :ordered, -> { order(:name) }

  def self.normalize_name(value)
    str = value.to_s
    str = str.unicode_normalize(:nfc) if str.encoding == Encoding::UTF_8 && str.valid_encoding?
    str = str.strip.sub(/\A#+/, "").strip.downcase.gsub(/\s+/, " ")
    str.encoding == Encoding::UTF_8 && str.valid_encoding? ? str.unicode_normalize(:nfc) : str
  end
end
