# The open deals of one pipeline grouped by stage, with a count and total per
# stage, loaded in one query for the board. Hidden stages show only while they
# hold open deals (Pipeline#visible_stages).
class DealBoard
  Column = Data.define(:stage, :deals, :tasked_deal_ids) do
    def count = deals.size
    def total = deals.sum(BigDecimal("0"), &:value)
    def empty? = deals.empty?

    # True when the deal has no open task about it, so nothing is planned next.
    def without_next_task?(deal) = tasked_deal_ids.exclude?(deal.id)
  end

  attr_reader :pipeline

  def initialize(pipeline)
    @pipeline = pipeline
  end

  def stages
    @stages ||= pipeline.visible_stages
  end

  def columns(only: nil)
    shown = only || stages
    deals = Deal.active.open.where(stage_id: shown.map(&:id))
      .includes(:contact, :company, :owner, :stage)
      .order(updated_at: :desc, id: :desc)
      .to_a
    tasked = Task.open.where(subject_type: "Deal", subject_id: deals.map(&:id)).distinct.pluck(:subject_id).to_set
    by_stage = deals.group_by(&:stage_id)
    shown.map { |stage| Column.new(stage: stage, deals: by_stage.fetch(stage.id, []), tasked_deal_ids: tasked) }
  end
end
