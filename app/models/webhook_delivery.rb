# One outbound delivery attempt sequence for a Webhook + event payload.
# Stores response metadata (4 KB cap) and supports manual Replay from /webhooks/:id.
# "held" waits for a paused webhook to be resumed.
class WebhookDelivery < ApplicationRecord
  STATUSES = %w[pending held succeeded failed].freeze

  belongs_to :webhook
  belongs_to :domain_event, optional: true

  validates :event_id, presence: true
  validates :event_type, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  scope :held, -> { where(status: "held") }

  def replay!
    replayed = webhook.deliveries.create!(
      domain_event: domain_event,
      event_id: "msg_replay_#{SecureRandom.hex(8)}",
      event_type: event_type,
      payload: payload,
      status: "pending"
    )
    DeliverWebhookJob.perform_later(replayed.id)
    replayed
  end
end
