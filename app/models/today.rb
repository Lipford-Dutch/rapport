# The work on the Today page: overdue and due-today tasks, rotting deals and
# open deals with no next task, for one member ("mine") or everyone ("team").
class Today
  SCOPES = %w[mine team].freeze
  TASKLESS_LIMIT = 10

  attr_reader :member, :scope, :date

  def initialize(member:, scope: nil, date: Date.current)
    @member = member
    @scope = SCOPES.include?(scope) ? scope : SCOPES.first
    @date = date
  end

  def mine?
    scope == "mine"
  end

  def tasks
    @tasks ||= owned(Task.needs_attention(date)).ordered.includes(:owner, :subject).to_a
  end

  def rotting_deals
    @rotting_deals ||= owned(Deal.rotting(date)).includes(:contact, :owner, :stage)
      .order(Arel.sql("COALESCE(deals.last_activity_at, deals.created_at) ASC"), :id).to_a
  end

  # Every open deal with no open task, newest first.
  def taskless_deals
    owned(Deal.without_next_task).includes(:contact, :owner, :stage).order(updated_at: :desc, id: :desc)
  end

  def first_taskless_deals
    @first_taskless_deals ||= taskless_deals.limit(TASKLESS_LIMIT).to_a
  end

  def taskless_count
    @taskless_count ||= owned(Deal.without_next_task).count
  end

  def caught_up?
    tasks.empty? && rotting_deals.empty? && taskless_count.zero?
  end

  def open_count = open_totals.first
  def open_value = open_totals.last
  def won_count = won_totals.first
  def won_value = won_totals.last

  # What the sidebar's badge counts: work that is late, due or going quiet. A
  # deal with no next task is worth a look on the page, not an alarm.
  def attention_count
    task_counts.last + owned(Deal.rotting(date)).count
  end

  def open_task_count = task_counts.first

  private
    def owned(relation)
      mine? ? relation.where(owner: member) : relation
    end

    # [open, of those overdue or due today], in one query: every page asks.
    def task_counts
      @task_counts ||= owned(Task.open).pick(
        Arel.sql("COUNT(*)"),
        Arel.sql("COALESCE(SUM(CASE WHEN due_on <= #{Task.connection.quote(date)} THEN 1 ELSE 0 END), 0)")
      ).map(&:to_i)
    end

    def open_totals
      @open_totals ||= totals(Deal.active.open)
    end

    def won_totals
      @won_totals ||= begin
        month = date.beginning_of_month.in_time_zone..date.end_of_month.in_time_zone.end_of_day
        totals(Deal.active.won.where(closed_at: month))
      end
    end

    def totals(relation)
      owned(relation).pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(value), 0)"))
    end
end
