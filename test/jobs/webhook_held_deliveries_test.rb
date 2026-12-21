require "test_helper"

# Events raised while a webhook is paused are held, not dropped, and sent in
# event order when it is resumed. Delivery logs are pruned with events.
class WebhookHeldDeliveriesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @webhook = Webhook.create!(name: "Paused hook", url: "https://hooks.example.com/in", event_types: [ "*" ])
    @sent = []
    @original_deliver = Rapport::Webhooks::Delivery.method(:deliver)
    sent = @sent
    Rapport::Webhooks::Delivery.define_singleton_method(:deliver) do |webhook:, delivery:, **|
      sent << delivery.payload["subject_id"]
      Rapport::Webhooks::Delivery::Result.new(success: true, status_code: 200, response_body: nil, duration_ms: 1, error_message: nil)
    end
  end

  teardown do
    Rapport::Webhooks::Delivery.define_singleton_method(:deliver, @original_deliver)
  end

  def emit(subject_id)
    DomainEvent.emit!(event_type: "contact.updated", subject_type: "Contact", subject_id: subject_id, actor: nil)
  end

  test "events raised while paused are held, then sent in event order on resume" do
    @webhook.update!(active: false)

    assert_no_enqueued_jobs(only: DeliverWebhookJob) { [ 3, 1, 2 ].each { |id| emit(id) } }
    assert_equal %w[held held held], @webhook.deliveries.order(:id).pluck(:status)
    assert_equal 3, @webhook.held_count

    assert_enqueued_with(job: ReleaseHeldWebhookDeliveriesJob) { @webhook.update!(active: true) }
    perform_enqueued_jobs(only: ReleaseHeldWebhookDeliveriesJob)

    assert_equal [ 3, 1, 2 ], @sent
    assert_equal %w[succeeded succeeded succeeded], @webhook.deliveries.order(:id).pluck(:status)
    assert_equal 0, @webhook.held_count
  end

  test "the pause a restore applies holds events too, and they survive in the database" do
    Webhook.where(id: @webhook.id).update_all(active: false) # what the restorer does
    emit(7)
    held = WebhookDelivery.where(webhook: @webhook, status: "held")
    assert_equal 1, held.count

    # A server restart loses nothing: the rows are the queue. Resuming sends them.
    Webhook.find(@webhook.id).update!(active: true)
    perform_enqueued_jobs(only: ReleaseHeldWebhookDeliveriesJob)
    assert_equal [ 7 ], @sent
  end

  test "a delivery whose job runs while paused is held, not left pending" do
    emit(5)
    delivery = @webhook.deliveries.sole
    @webhook.update!(active: false)

    DeliverWebhookJob.perform_now(delivery.id)
    assert_equal "held", delivery.reload.status
    assert_empty @sent
  end

  test "the daily job sends what an interrupted release left held" do
    @webhook.update!(active: false)
    emit(9)
    Webhook.where(id: @webhook.id).update_all(active: true) # resumed, release job lost

    assert_enqueued_with(job: ReleaseHeldWebhookDeliveriesJob, args: [ @webhook.id ]) do
      DailyDomainEventsJob.perform_now(today: Date.current, retention_days: 30)
    end
  end

  test "the webhooks pages say how many deliveries are waiting" do
    @webhook.update!(active: false)
    emit(1)
    emit(2)
    sign_in_as users(:owner)

    get webhooks_path
    assert_match "2 waiting", response.body
    get webhook_path(@webhook)
    assert_match "2 deliveries are waiting", response.body
  end

  test "delivery logs are pruned with the events they belong to" do
    old = emit(1)
    old.update_columns(occurred_at: 40.days.ago)
    @webhook.deliveries.update_all(created_at: 40.days.ago)
    old_delivery = @webhook.deliveries.sole
    recent = emit(2).webhook_deliveries.sole

    DailyDomainEventsJob.perform_now(today: Date.current, retention_days: 30)
    assert_not WebhookDelivery.exists?(old_delivery.id)
    assert WebhookDelivery.exists?(recent.id)
  end
end
