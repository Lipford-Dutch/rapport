# An ordered set of open stages. Packs create and update pipelines by key and
# each pipeline belongs to the pack that installed it. The primary pipeline is
# the active one with the lowest position; an unused pipeline can be archived.
class Pipeline < ApplicationRecord
  include Archivable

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
  validates_length_when_changed :key, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :pack_name, maximum: SHORT_TEXT_MAX

  scope :ordered, -> { order(:position, :id) }

  # The primary pipeline: the first active one, creating the default if none exists.
  def self.current
    active.ordered.first || ensure_default!
  end

  def self.find_active(key)
    active.find_by(key: key.to_s) if key.present?
  end

  # The stages the board and stage pickers offer. A hidden stage keeps its
  # deals: it stays while open deals sit in it (or it is the given stage, a
  # deal's own) and leaves once it is empty.
  def visible_stages(including: nil)
    hidden = stages.select(&:hidden?)
    return stages.to_a if hidden.empty?

    occupied = Deal.active.open.where(stage_id: hidden.map(&:id)).distinct.pluck(:stage_id)
    stages.reject { |stage| stage.hidden? && stage.id != including&.id && occupied.exclude?(stage.id) }
  end

  def primary?
    active? && self.class.current == self
  end

  # Moves this pipeline to the front; the others keep their order behind it.
  def make_primary!
    others = self.class.where.not(id: id).ordered.to_a
    transaction do
      [ self, *others ].each_with_index do |pipeline, index|
        pipeline.update!(position: index) unless pipeline.position == index
      end
    end
  end

  # Refused while open deals use it, or when it is the last active pipeline.
  def archive!
    errors.clear
    if (open_count = deals.open.count).positive?
      errors.add(:base, "#{name} still has #{open_count} open #{"deal".pluralize(open_count)}; mark them won or lost before archiving it")
    elsif self.class.active.where.not(id: id).none?
      errors.add(:base, "#{name} is the only active pipeline")
    end
    raise ActiveRecord::RecordInvalid, self if errors.any?

    super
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
