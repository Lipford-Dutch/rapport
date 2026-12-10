require "test_helper"

class WebhookJobsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "DeliverWebhookJob marks SSRF-blocked addresses failed immediately without retrying" do
    webhook = Webhook.create!(name: "Blocked Hook", url: "http://127.0.0.1:9999/hook", event_types: [ "*" ])
    delivery = webhook.deliveries.create!(event_id: "evt_ssrf_1", event_type: "webhook.ping", payload: { ok: true })

    assert_no_enqueued_jobs do
      DeliverWebhookJob.perform_now(delivery.id)
    end

    delivery.reload
    webhook.reload
    assert_equal "failed", delivery.status
    assert_equal 1, delivery.attempt_count
    assert_match(/blocked address/i, delivery.error_message)
    assert_equal 1, webhook.consecutive_failures
  end

  test "DailyDomainEventsJob emits deduplicated deal.rotting and task.due events and prunes old events" do
    stage = stages(:qualified)
    stage.update!(rotting_days: 5)
    deal = deals(:renewal)
    deal.update_columns(stage_id: stage.id, status: "open", archived_at: nil, last_activity_at: 10.days.ago)

    task = tasks(:call_jordan)
    task.update_columns(due_on: Date.current, completed_at: nil)

    old_event = DomainEvent.emit!(
      event_type: "contact.created",
      subject_type: "Contact",
      subject_id: contacts(:maya).id,
      occurred_at: 40.days.ago
    )

    first_run = DailyDomainEventsJob.perform_now(today: Date.current, retention_days: 30)
    assert_operator first_run[:rotting_deals], :>=, 1
    assert_operator first_run[:due_tasks], :>=, 1
    assert_operator first_run[:pruned_events], :>=, 1
    assert_not DomainEvent.exists?(old_event.id)
    assert DomainEvent.exists?(event_type: "deal.rotting", subject_id: deal.id)
    assert DomainEvent.exists?(event_type: "task.due", subject_id: task.id)

    # Second run on the same day emits 0 duplicates
    second_run = DailyDomainEventsJob.perform_now(today: Date.current, retention_days: 30)
    assert_equal 0, second_run[:rotting_deals]
    assert_equal 0, second_run[:due_tasks]
  end
end
