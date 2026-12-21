# Append-only outbox record of a core CRM domain event. Emitted in after_commit
# on Contact, Company, Deal, Task, and Activity mutations, plus daily rotting
# deal and due task checks. Consumed by outbound webhooks and GET /api/v1/events.
class DomainEvent < ApplicationRecord
  EVENT_TYPES = %w[
    contact.created contact.updated contact.archived contact.restored contact.merged contact.erased
    company.created company.updated company.archived company.restored company.merged company.erased
    deal.created deal.updated deal.archived deal.restored deal.erased
    deal.stage_changed deal.won deal.lost deal.reopened deal.rotting
    task.created task.updated task.completed task.reopened task.due
    activity.created activity.updated activity.deleted
  ].freeze

  belongs_to :actor, class_name: "User", optional: true
  has_many :webhook_deliveries, dependent: :nullify

  validates :event_type, presence: true
  validates :subject_type, presence: true
  validates :subject_id, presence: true
  validates :occurred_at, presence: true

  scope :ordered, -> { order(:id) }
  scope :since, ->(since_id) { where("id > ?", since_id.to_i) }
  scope :older_than, ->(cutoff) { where(occurred_at: ...cutoff) }

  def self.matching_types(types)
    list = Array(types).flat_map { |t| t.to_s.split(",") }.map(&:strip).reject(&:empty?).uniq
    return all if list.empty? || list.include?("*")

    exact = []
    prefixes = []
    list.each do |pattern|
      if pattern.end_with?(".*")
        prefixes << "#{pattern.delete_suffix('*')}%"
      else
        exact << pattern
      end
    end

    clauses = []
    binds = []
    if exact.any?
      clauses << "event_type IN (?)"
      binds << exact
    end
    prefixes.each do |prefix|
      clauses << "event_type LIKE ?"
      binds << prefix
    end

    where(clauses.join(" OR "), *binds)
  end

  def self.suppress
    prev = Thread.current[:rapport_suppress_domain_events]
    Thread.current[:rapport_suppress_domain_events] = true
    yield
  ensure
    Thread.current[:rapport_suppress_domain_events] = prev
  end

  def self.suppressed?
    Thread.current[:rapport_suppress_domain_events] == true
  end

  # Emits a DomainEvent and enqueues outbound webhook deliveries for every
  # active matching Webhook. When dedup_key is provided and already exists,
  # returns nil without creating a duplicate event.
  def self.emit!(event_type:, subject_type:, subject_id:, payload: {}, actor: Current.user, agent_name: Current.agent_name, dedup_key: nil, occurred_at: Time.current)
    return nil if suppressed?

    event = create!(
      event_type: event_type.to_s,
      subject_type: subject_type.to_s,
      subject_id: subject_id,
      actor: actor,
      agent_name: agent_name.presence,
      payload: payload || {},
      dedup_key: dedup_key.presence,
      occurred_at: occurred_at
    )

    event.dispatch_webhooks!
    Rapport::Link::Outbox.record_domain_event(event)
    event
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  # Webhook delivery logs carry their own copy of the payload, so they go on
  # the same retention; held deliveries older than that are dropped too.
  def self.prune!(retention_days: Rapport::Settings.event_retention_days)
    cutoff = retention_days.to_i.days.ago
    WebhookDelivery.where(created_at: ...cutoff).delete_all
    older_than(cutoff).delete_all
  end

  def dispatch_webhooks!
    Webhook.dispatch!(self)
  end

  def webhook_payload
    {
      **Rapport::RecordLink.fields(subject_type, subject_id, payload),
      id: "evt_#{id}",
      event_id: id,
      event_type: event_type,
      occurred_at: occurred_at.utc.iso8601,
      subject_type: subject_type,
      subject_id: subject_id,
      actor_id: actor_id,
      agent_name: agent_name,
      data: payload
    }
  end

  def to_cli_hash
    {
      **Rapport::RecordLink.fields(subject_type, subject_id, payload),
      id: id,
      event_type: event_type,
      subject_type: subject_type,
      subject_id: subject_id,
      actor_id: actor_id,
      agent_name: agent_name,
      payload: payload,
      occurred_at: occurred_at.utc.iso8601,
      created_at: created_at.utc.iso8601
    }
  end
end
