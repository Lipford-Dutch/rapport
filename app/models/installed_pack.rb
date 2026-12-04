class InstalledPack < ApplicationRecord
  NAME_FORMAT = /\A[a-z][a-z0-9-]*\z/
  VERSION_FORMAT = /\A\d+\.\d+\.\d+\z/

  normalizes :name, with: ->(v) { v.to_s.strip.downcase }
  normalizes :version, with: ->(v) { v.to_s.strip }
  normalizes :description, :source_note, with: ->(v) { v.to_s.strip.presence }

  validates :name, presence: true, uniqueness: true, format: { with: NAME_FORMAT }
  validates :version, presence: true, format: { with: VERSION_FORMAT }
  validates :installed_at, presence: true

  scope :ordered, -> { order(installed_at: :desc, id: :desc) }

  def self.latest
    ordered.first
  end

  def semver
    Gem::Version.new(version)
  end
end
