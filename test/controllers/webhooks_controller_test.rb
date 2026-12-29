require "test_helper"

class WebhooksControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "non-owner member receives 403 on /webhooks" do
    sign_in_as users(:member)
    get webhooks_path
    assert_response :forbidden
  end

  test "owner can create, ping, inspect deliveries, replay, update, and delete webhooks" do
    sign_in_as users(:owner)

    get webhooks_path
    assert_response :success

    assert_difference "Webhook.count", 1 do
      post webhooks_path, params: {
        webhook: {
          name: "Ops Bus",
          url: "https://hooks.example.com/rapport",
          event_types_text: "deal.won, deal.stage_changed"
        }
      }
    end
    assert_response :created
    webhook = Webhook.order(:id).last
    assert_equal %w[deal.won deal.stage_changed], webhook.event_types
    assert_includes response.body, webhook.secret

    assert_enqueued_with(job: DeliverWebhookJob) do
      post ping_webhook_path(webhook)
    end
    assert_redirected_to webhook_path(webhook)

    get webhooks_path
    assert_select "form[data-turbo-confirm*='including any still waiting to be sent. This cannot be undone.']"

    delivery = webhook.deliveries.last
    assert_equal "webhook.ping", delivery.event_type

    get webhook_path(webhook)
    assert_response :success
    assert_includes response.body, delivery.event_id

    assert_enqueued_with(job: DeliverWebhookJob) do
      post replay_delivery_webhook_path(webhook, delivery_id: delivery.id)
    end
    assert_redirected_to webhook_path(webhook)
    assert_equal 2, webhook.deliveries.count

    patch webhook_path(webhook), params: { webhook: { name: "Ops Bus Renamed", active: false } }
    assert_redirected_to webhook_path(webhook)
    assert_equal "Ops Bus Renamed", webhook.reload.name
    assert_not webhook.active?

    assert_difference "Webhook.count", -1 do
      delete webhook_path(webhook)
    end
    assert_redirected_to webhooks_path
  end
end
