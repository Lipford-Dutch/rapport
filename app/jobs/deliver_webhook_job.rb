# Delivers a single WebhookDelivery over HTTP POST via Solid Queue with
# exponential/polynomial backoff retries (5 attempts total).
# Blocked SSRF addresses fail immediately without retrying; a host that does not
# resolve is retried. A paused webhook holds the delivery until it is resumed.
class DeliverWebhookJob < ApplicationJob
  queue_as :default

  retry_on Rapport::Webhooks::DeliveryError, wait: :polynomially_longer, attempts: 5

  def perform(delivery_id)
    delivery = WebhookDelivery.includes(:webhook).find_by(id: delivery_id)
    return unless delivery&.webhook
    return delivery.update!(status: "held") unless delivery.webhook.active?

    webhook = delivery.webhook
    attempt = delivery.attempt_count + 1

    begin
      result = Rapport::Webhooks::Delivery.deliver(webhook: webhook, delivery: delivery)
    rescue Rapport::Webhooks::Address::InvalidUrl, Rapport::Webhooks::Address::BlockedAddress => e
      delivery.update!(
        status: "failed",
        attempt_count: attempt,
        error_message: e.message,
        delivered_at: Time.current
      )
      webhook.record_delivery_result!(
        Rapport::Webhooks::Delivery::Result.new(
          success: false,
          status_code: nil,
          response_body: nil,
          duration_ms: 0,
          error_message: e.message
        )
      )
      return
    end

    delivery.update!(
      status: result.success ? "succeeded" : "failed",
      attempt_count: attempt,
      response_code: result.status_code,
      response_body: result.response_body,
      error_message: result.error_message,
      duration_ms: result.duration_ms,
      delivered_at: Time.current
    )
    webhook.record_delivery_result!(result)

    raise Rapport::Webhooks::DeliveryError, (result.error_message || "Webhook delivery failed") unless result.success
  end
end
