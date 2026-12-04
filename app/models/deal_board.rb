# The open deals of one pipeline grouped by stage, with a count and total per
# stage, loaded in one query for the board.
class DealBoard
  Column = Data.define(:stage, :deals) do
    def count = deals.size
    def total = deals.sum(BigDecimal("0"), &:value)
  end

  attr_reader :pipeline

  def initialize(pipeline)
    @pipeline = pipeline
  end

  def stages
    @stages ||= pipeline.stages.to_a
  end

  def columns(only: nil)
    shown = only || stages
    deals = Deal.active.open.where(stage_id: shown.map(&:id))
      .includes(:contact, :company, :owner)
      .order(updated_at: :desc, id: :desc)
      .group_by(&:stage_id)
    shown.map { |stage| Column.new(stage: stage, deals: deals.fetch(stage.id, [])) }
  end
end
