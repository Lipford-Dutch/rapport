# An open stage in a pipeline. Won and lost are a deal's status, never stages.
class Stage < ApplicationRecord
  belongs_to :pipeline
  has_many :deals, dependent: :restrict_with_error

  normalizes :key, :name, with: ->(v) { v.strip }

  validates :key, presence: true, uniqueness: { scope: :pipeline_id }, length: { maximum: SHORT_TEXT_MAX }, format: { with: /\A[a-z0-9_-]+\z/ }
  validates :name, presence: true, length: { maximum: SHORT_TEXT_MAX }

  def next_stage
    pipeline.stages.find { |stage| stage.position > position || (stage.position == position && stage.id > id) }
  end

  def number
    pipeline.stages.index(self).to_i + 1
  end
end
