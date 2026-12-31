# The work on the Today page: overdue and due-today tasks, rotting deals and
# open deals with no next task, for one member ("mine") or everyone ("team").
class Today
  SCOPES = %w[mine team].freeze
  TASKLESS_LIMIT = 10
  COMING_UP_DAYS = 7
  GETTING_STARTED_DONE_KEY = "getting_started_done".freeze

  GettingStartedStep = Data.define(:key, :label, :done, :owner_only)

  attr_reader :member, :scope, :date, :since

  # since: when the page was opened. A task finished after that keeps its place
  # in the lists the page shows, so that nothing in them moves. Only the open
  # ones count as work.
  def initialize(member:, scope: nil, date: Date.current, since: nil)
    @member = member
    @scope = SCOPES.include?(scope) ? scope : SCOPES.first
    @date = date
    @since = since
  end

  def mine?
    scope == "mine"
  end

  def tasks = listed_tasks.reject(&:done?)
  def coming_up_tasks = listed_coming_up_tasks.reject(&:done?)

  def listed_tasks
    @listed_tasks ||= listed(Task.where(due_on: ..date))
  end

  def listed_coming_up_tasks
    @listed_coming_up_tasks ||= listed(Task.where(due_on: (date + 1)..(date + COMING_UP_DAYS)))
  end

  def has_crm_data?
    return @has_crm_data if defined?(@has_crm_data)

    @has_crm_data = Contact.exists? || Deal.exists?
  end

  def getting_started_steps
    @getting_started_steps ||= begin
      steps = [
        GettingStartedStep.new(key: :contacts, label: "Add or import contacts", done: Contact.exists?, owner_only: false),
        GettingStartedStep.new(key: :deal, label: "Add a deal", done: Deal.exists?, owner_only: false),
        GettingStartedStep.new(key: :teammate, label: "Add a teammate", done: User.active.count >= 2, owner_only: true),
        GettingStartedStep.new(key: :agent, label: "Connect an agent or the command line", done: ApiToken.exists?, owner_only: false)
      ]
      member.owner? ? steps : steps.reject(&:owner_only)
    end
  end

  def show_getting_started?
    return false if WorkspaceSetting.get(GETTING_STARTED_DONE_KEY) == "1"
    return false if WorkspaceSetting.get(self.class.dismissed_key_for(member)) == "1"

    steps = getting_started_steps
    if steps.all?(&:done)
      WorkspaceSetting.set(GETTING_STARTED_DONE_KEY, "1") if member.owner?
      return false
    end

    true
  end

  def self.dismiss_getting_started!(member)
    WorkspaceSetting.set(dismissed_key_for(member), "1")
  end

  def self.dismissed_key_for(member)
    "getting_started_dismissed_#{member.id}"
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
    has_crm_data? && tasks.empty? && rotting_deals.empty? && taskless_count.zero?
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
    def listed(tasks)
      shown = tasks.open
      shown = shown.or(tasks.done.where(completed_at: since..)) if since
      owned(shown).ordered.includes(:owner, :subject).to_a
    end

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
