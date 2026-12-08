# Today: a summary strip, then the work to do now (overdue and due-today tasks,
# rotting deals, open deals with no open task) and the team's latest entries.
class NeedsAttentionController < ApplicationController
  RECENT_ACTIVITY_LIMIT = 10

  def show
    @today = Date.current
    @tasks = Task.needs_attention(@today).ordered.includes(:owner, :subject)
    @rotting_deals = Deal.rotting(@today).includes(:contact, :owner, :stage)
      .order(Arel.sql("COALESCE(deals.last_activity_at, deals.created_at) ASC"), :id).to_a
    @deals = Deal.without_next_task.includes(:contact, :owner, :stage).order(updated_at: :desc, id: :desc).to_a
    @open_count, @open_value = Deal.active.open.pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(value), 0)"))
    month = @today.beginning_of_month.in_time_zone..@today.end_of_month.in_time_zone.end_of_day
    @won_count, @won_value = Deal.active.won.where(closed_at: month).pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(value), 0)"))
    @activities = Activity.where(system_entry: false).newest_first.includes(:user, :subject).limit(RECENT_ACTIVITY_LIMIT)
  end
end
