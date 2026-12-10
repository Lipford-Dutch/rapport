# One step of a deal through its stages: the stage it was made in (no
# from_stage) or a move from one to another. Written by Deal whenever its stage
# is saved, whatever made the change, and never edited. Stages are kept by id,
# so a report over the history stays true when one is renamed.
class DealStageChange < ApplicationRecord
  belongs_to :deal
  belongs_to :from_stage, class_name: "Stage", optional: true
  belongs_to :to_stage, class_name: "Stage"
  belongs_to :changed_by, class_name: "User", optional: true

  validates :changed_at, presence: true

  scope :in_order, -> { order(:changed_at, :id) }

  def readonly?
    persisted?
  end
end
