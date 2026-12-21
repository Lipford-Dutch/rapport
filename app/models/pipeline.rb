# An ordered set of open stages. Packs create and update pipelines by key and
# each pipeline belongs to the pack that installed it. The primary pipeline is
# the active one with the lowest position; an unused pipeline can be archived.
class Pipeline < ApplicationRecord
  include Archivable

  DEFAULT_KEY = "default"
  # Key, name, probability and rotting days: the general pack's pipeline.
  DEFAULT_STAGES = [
    [ "lead", "Lead", 10, 7 ],
    [ "qualified", "Qualified", 25, 10 ],
    [ "proposal", "Proposal", 50, 14 ],
    [ "negotiation", "Negotiation", 75, 14 ]
  ].freeze

  has_many :stages, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :pipeline
  has_many :deals, dependent: :restrict_with_error

  normalizes :key, :name, with: ->(v) { v.strip }

  validates :key, presence: true, uniqueness: true, format: { with: /\A[a-z0-9_-]+\z/ }
  validates_length_when_changed :key, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :pack_name, maximum: SHORT_TEXT_MAX

  # A pipeline made in the app: the names of its first stages, in order. Its
  # key comes from its name and never changes; it belongs to no pack.
  attribute :first_stage_names
  MAX_FIRST_STAGES = 30

  validate :first_stages_are_usable, on: :create, unless: -> { first_stage_names.nil? }
  before_validation :assign_key_and_position, on: :create
  after_create :add_first_stages, unless: -> { first_stage_names.nil? }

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

  # The stages a new deal starts in unless told otherwise: the ones not hidden
  # (or, where a pack hides them all, every one).
  def offered_stages
    stages.reject(&:hidden?).presence || stages.to_a
  end

  # Moves a stage one place up (-1) or down (1). True when it moved.
  def move_stage!(stage, delta)
    order = stages.reload.to_a
    index = order.index(stage)
    target = index + delta
    return false unless target.between?(0, order.size - 1)

    order.insert(target, order.delete_at(index))
    place_stages!(order)
    true
  end

  # Numbers the stages in the order given.
  def place_stages!(order)
    transaction do
      order.each_with_index { |stage, index| stage.update!(position: index) unless stage.position == index }
    end
    stages.reset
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

  private
    def first_stages
      Array(first_stage_names).map { |name| name.to_s.strip }.compact_blank
    end

    def first_stages_are_usable
      names = first_stages
      errors.add(:base, "Give it at least one stage") if names.empty?
      errors.add(:base, "Give it at most #{MAX_FIRST_STAGES} stages; add more later") if names.size > MAX_FIRST_STAGES
      too_long = names.find { |name| name.length > SHORT_TEXT_MAX }
      errors.add(:base, "The stage name #{too_long.truncate(40)} is too long (#{SHORT_TEXT_MAX} characters at most)") if too_long
    end

    def assign_key_and_position
      return if key.present? || name.blank?

      base = name.strip.parameterize(separator: "_").first(SHORT_TEXT_MAX - 10).presence || "pipeline"
      # Pipelines are few; every key is read, archived ones included.
      taken = self.class.pluck(:key).to_set
      self.key = [ base, *(2..).lazy.map { |n| "#{base}_#{n}" }.first(taken.size) ].find { |candidate| taken.exclude?(candidate) }
      self.position = self.class.maximum(:position).to_i + 1 if self.class.exists?
    end

    def add_first_stages
      first_stages.each_with_index { |name, index| stages.create!(name: name, position: index) }
      stages.reset
    end

  public

  # Idempotent: creates the default pipeline and its stages, or adds missing stages.
  def self.ensure_default!
    transaction do
      pipeline = find_or_create_by!(key: DEFAULT_KEY) { |p| p.name = "Sales pipeline" }
      DEFAULT_STAGES.each_with_index do |(key, name, probability, rotting_days), index|
        pipeline.stages.find_or_create_by!(key: key) do |stage|
          stage.name = name
          stage.position = index
          stage.probability = probability
          stage.rotting_days = rotting_days
        end
      end
      pipeline
    end
  end
end
