# An ordered set of open stages. Packs create and update pipelines by key (M4);
# until then db/seeds.rb and Pipeline.current make one default pipeline.
class Pipeline < ApplicationRecord
  DEFAULT_KEY = "default"
  DEFAULT_STAGES = [
    %w[lead Lead],
    %w[qualified Qualified],
    %w[proposal Proposal],
    %w[negotiation Negotiation]
  ].freeze

  has_many :stages, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :pipeline
  has_many :deals, dependent: :restrict_with_error

  normalizes :key, :name, with: ->(v) { v.strip }

  validates :key, presence: true, uniqueness: true, format: { with: /\A[a-z0-9_-]+\z/ }
  validates :name, presence: true

  scope :ordered, -> { order(:position, :id) }

  # The pipeline the UI shows: the first one, creating the default if none exists.
  def self.current
    ordered.first || ensure_default!
  end

  # Idempotent: creates the default pipeline and its stages, or adds missing stages.
  def self.ensure_default!
    transaction do
      pipeline = find_or_create_by!(key: DEFAULT_KEY) { |p| p.name = "Sales pipeline" }
      DEFAULT_STAGES.each_with_index do |(key, name), index|
        pipeline.stages.find_or_create_by!(key: key) do |stage|
          stage.name = name
          stage.position = index
        end
      end
      pipeline
    end
  end
end
