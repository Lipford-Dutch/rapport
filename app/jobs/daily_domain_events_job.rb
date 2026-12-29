# Daily Solid Queue recurring job that:
# 1. Emits deduplicated deal.rotting events for open active deals past their stage's rotting_days.
# 2. Emits deduplicated task.due events for open tasks due today or overdue.
# 3. Prunes DomainEvent records and webhook delivery logs older than the configured retention window (default 30 days).
# 4. Releases deliveries still held by a webhook that is active again (a release cut short by a restart).
# 5. Deletes stored API responses whose Idempotency-Key has expired; they hold record data.
class DailyDomainEventsJob < ApplicationJob
  queue_as :default

  def perform(today: Date.current, retention_days: Rapport::Settings.event_retention_days)
    date = today.is_a?(Date) ? today : Date.iso8601(today.to_s)
    date_key = date.iso8601

    rotting_count = emit_rotting_deals!(date, date_key)
    due_task_count = emit_due_tasks!(date, date_key)
    pruned_count = DomainEvent.prune!(retention_days: retention_days)
    pruned_key_count = ApiIdempotencyKey.prune_expired!
    Webhook.active.with_held_deliveries.find_each { |webhook| ReleaseHeldWebhookDeliveriesJob.perform_later(webhook.id) }

    {
      date: date_key,
      rotting_deals: rotting_count,
      due_tasks: due_task_count,
      pruned_events: pruned_count,
      pruned_idempotency_keys: pruned_key_count
    }
  end

  private
    def emit_rotting_deals!(date, date_key)
      count = 0
      Deal.rotting(date).includes(:stage, :contact, :company).find_each do |deal|
        event = DomainEvent.emit!(
          event_type: "deal.rotting",
          subject_type: "Deal",
          subject_id: deal.id,
          dedup_key: "deal.rotting:#{deal.id}:#{date_key}",
          actor: nil,
          agent_name: "rapport",
          payload: deal.to_cli_hash.deep_stringify_keys.merge(
            "days_since_activity" => deal.days_since_activity(date),
            "rotting_days" => deal.stage&.rotting_days
          )
        )
        count += 1 if event
      end
      count
    end

    def emit_due_tasks!(date, date_key)
      count = 0
      Task.needs_attention(date).includes(:owner).find_each do |task|
        event = DomainEvent.emit!(
          event_type: "task.due",
          subject_type: "Task",
          subject_id: task.id,
          dedup_key: "task.due:#{task.id}:#{date_key}",
          actor: nil,
          agent_name: "rapport",
          payload: task.to_cli_hash.deep_stringify_keys.merge(
            "overdue" => task.overdue?(date),
            "days_overdue" => task.overdue?(date) ? task.days_overdue(date) : 0
          )
        )
        count += 1 if event
      end
      count
    end
end
