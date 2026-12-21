# Outbound webhook subscription managed by workspace owners under /webhooks.
# Signs deliveries with Standard Webhooks headers + X-Rapport-Signature-256.
class Webhook < ApplicationRecord
  belongs_to :created_by, class_name: "User", optional: true
  has_many :deliveries, class_name: "WebhookDelivery", dependent: :delete_all

  attr_reader :revealed_secret

  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :url, with: ->(v) { v.to_s.strip }

  before_validation :assign_secret, on: :create
  before_validation :normalize_event_types

  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates :url, presence: true
  validates_length_when_changed :url, maximum: 2000
  validates :secret, presence: true
  validate :url_must_be_safe
  validate :event_types_must_be_valid

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(created_at: :desc, id: :desc) }
  scope :with_held_deliveries, -> { where(id: WebhookDelivery.held.select(:webhook_id)) }

  after_update_commit :release_held_later, if: -> { saved_change_to_active?(to: true) }

  # Every subscribed webhook gets a delivery; a paused one holds it until resumed.
  def self.dispatch!(domain_event)
    find_each do |webhook|
      webhook.enqueue_delivery!(domain_event: domain_event) if webhook.subscribed_to?(domain_event.event_type)
    end
  end

  def subscribed_to?(event_type)
    types = Array(event_types).map(&:to_s).reject(&:empty?)
    return true if types.empty? || types.include?("*")

    types.any? do |pattern|
      if pattern.end_with?(".*")
        event_type.to_s.start_with?(pattern.delete_suffix("*"))
      else
        pattern == event_type.to_s
      end
    end
  end

  def enqueue_delivery!(domain_event:)
    delivery = deliveries.create!(
      domain_event: domain_event,
      event_id: "evt_#{domain_event.id}_#{SecureRandom.hex(4)}",
      event_type: domain_event.event_type,
      payload: domain_event.webhook_payload,
      status: active? ? "pending" : "held"
    )
    DeliverWebhookJob.perform_later(delivery.id) if active?
    delivery
  end

  def held_count
    deliveries.held.count
  end

  # Sends held deliveries one at a time in the order they were raised.
  def release_held!
    deliveries.held.find_each do |delivery| # find_each walks ids upward: event order
      break unless self.class.where(id: id, active: true).exists?

      delivery.update!(status: "pending")
      DeliverWebhookJob.perform_now(delivery.id)
    end
  end

  def enqueue_ping!(by: Current.user)
    event_id = "msg_ping_#{SecureRandom.hex(8)}"
    delivery = deliveries.create!(
      event_id: event_id,
      event_type: "webhook.ping",
      payload: {
        id: event_id,
        event_type: "webhook.ping",
        occurred_at: Time.current.utc.iso8601,
        webhook_id: id,
        webhook_name: name,
        actor_id: by&.id,
        data: { message: "Test ping from rapport" }
      },
      status: "pending"
    )
    DeliverWebhookJob.perform_later(delivery.id)
    delivery
  end

  def record_delivery_result!(result)
    if result.success
      update!(
        last_delivered_at: Time.current,
        last_status_code: result.status_code,
        last_error: nil,
        consecutive_failures: 0
      )
    else
      update!(
        last_delivered_at: Time.current,
        last_status_code: result.status_code,
        last_error: result.error_message,
        consecutive_failures: consecutive_failures + 1
      )
    end
  end

  private
    def release_held_later
      ReleaseHeldWebhookDeliveriesJob.perform_later(id) if deliveries.held.exists?
    end

    def assign_secret
      return if secret.present?

      self.secret = Rapport::Webhooks::Signer.generate_secret
      @revealed_secret = secret
    end

    def normalize_event_types
      raw = event_types
      list = case raw
      when String then raw.split(",")
      when Array then raw
      else []
      end
      self.event_types = list.map { |v| v.to_s.strip }.reject(&:empty?).uniq
    end

    def url_must_be_safe
      return if url.blank?

      Rapport::Webhooks::Address.parse!(url)
    rescue Rapport::Webhooks::Address::InvalidUrl => e
      errors.add(:url, e.message)
    end

    def event_types_must_be_valid
      allowed = DomainEvent::EVENT_TYPES + %w[* contact.* company.* deal.* task.* activity.*]
      invalid = Array(event_types) - allowed
      return if invalid.empty?

      errors.add(:event_types, "contains unknown event types: #{invalid.join(', ')}")
    end
end
