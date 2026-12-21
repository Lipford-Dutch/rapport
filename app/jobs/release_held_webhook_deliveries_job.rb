# Sends the deliveries a webhook held while it was paused, one after another
# in event order. A failure is retried by DeliverWebhookJob's own backoff;
# pausing again stops the release and the rest stay held.
class ReleaseHeldWebhookDeliveriesJob < ApplicationJob
  queue_as :default

  def perform(webhook_id)
    webhook = Webhook.find_by(id: webhook_id)
    webhook&.release_held!
  end
end
