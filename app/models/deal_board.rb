# The open deals of one pipeline grouped by stage, with a count and total per
# stage, loaded in one query for the board. Hidden stages show only while they
# hold open deals (Pipeline#visible_stages). An owner narrows the cards, the
# counts and the totals to that member's deals.
class DealBoard
  Column = Data.define(:stage, :deals, :tasked_deal_ids) do
    def count = deals.size
    def total = deals.sum(BigDecimal("0"), &:value)
    def empty? = deals.empty?

    # True when the deal has no open task about it, so nothing is planned next.
    def without_next_task?(deal) = tasked_deal_ids.exclude?(deal.id)
  end

  attr_reader :pipeline, :owner

  def initialize(pipeline, owner: nil)
    @pipeline = pipeline
    @owner = owner
  end

  def stages
    @stages ||= pipeline.visible_stages
  end

  # True when no stage holds a deal shown on this board.
  def empty?
    !open_deals.where(stage_id: stages.map(&:id)).exists?
  end

  def columns(only: nil)
    shown = only || stages
    deals = open_deals.where(stage_id: shown.map(&:id))
      .includes(:contact, :company, :owner, :stage)
      .order(updated_at: :desc, id: :desc)
      .to_a
    tasked = Task.open.where(subject_type: "Deal", subject_id: deals.map(&:id)).distinct.pluck(:subject_id).to_set
    by_stage = deals.group_by(&:stage_id)
    shown.map { |stage| Column.new(stage: stage, deals: by_stage.fetch(stage.id, []), tasked_deal_ids: tasked) }
  end

  private
    def open_deals
      scope = Deal.active.open
      owner ? scope.where(owner: owner) : scope
    end
end
