# An open stage in a pipeline. Won and lost are a deal's status, never stages.
# A hidden stage keeps its deals but leaves the board and pickers once empty.
class Stage < ApplicationRecord
  MAX_ROTTING_DAYS = 3650

  belongs_to :pipeline
  has_many :deals, dependent: :restrict_with_error

  normalizes :key, :name, with: ->(v) { v.strip }

  validates :key, presence: true, uniqueness: { scope: :pipeline_id }, format: { with: /\A[a-z0-9_-]+\z/ }
  validates_length_when_changed :key, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  # The chance, 0 to 100, that a deal in this stage closes as won; nil is unset.
  validates :probability, numericality: { only_integer: true, in: 0..100 }, allow_nil: true
  # Days an open deal may go without a member-written activity before it is
  # flagged as rotting; nil means deals in this stage never rot.
  validates :rotting_days, numericality: { only_integer: true, in: 1..MAX_ROTTING_DAYS }, allow_nil: true

  scope :with_rotting_days, -> { where.not(rotting_days: nil) }

  # The next stage a deal can advance to; an empty hidden stage is skipped.
  def next_stage
    pipeline.visible_stages.find { |stage| stage.position > position || (stage.position == position && stage.id > id) }
  end

  def number
    pipeline.stages.index(self).to_i + 1
  end
end
