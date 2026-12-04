class Company < ApplicationRecord
  include Archivable
  include Trackable

  SORT_COLUMNS = %w[name website phone created_at updated_at].freeze
  DEFAULT_SORT = "name"

  has_many :contacts, dependent: :nullify
  has_many :deals, dependent: :nullify

  normalizes :name, with: ->(v) { v.strip }
  normalizes :website, :phone, :address, :notes, :external_id, with: ->(v) { v.strip.presence }

  validates :name, presence: true
  validates :external_id, uniqueness: true, allow_nil: true
  validates :website, format: {
    with: /\Ahttps?:\/\/[^\s]+\z/i,
    message: "must start with http:// or https://"
  }, allow_nil: true

  scope :sorted_by, ->(column, direction = "asc") {
    col = SORT_COLUMNS.include?(column.to_s) ? column.to_s : DEFAULT_SORT
    dir = direction.to_s.downcase == "desc" ? :desc : :asc
    order(arel_table[col].send(dir), id: :asc)
  }

  def self.sort_column(column)
    SORT_COLUMNS.include?(column.to_s) ? column.to_s : DEFAULT_SORT
  end

  def self.sort_direction(direction)
    direction.to_s.downcase == "desc" ? "desc" : "asc"
  end

  def to_cli_hash
    {
      id: id,
      external_id: external_id,
      name: name,
      website: website,
      phone: phone,
      address: address,
      notes: notes,
      archived_at: archived_at&.utc&.iso8601,
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601
    }
  end
end
