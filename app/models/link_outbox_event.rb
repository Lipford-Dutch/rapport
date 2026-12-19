# One event Rapport sends one peer: written once, pushed with retries when the
# peer takes pushes, and served from the pull feed either way (SPEC §8).
class LinkOutboxEvent < ApplicationRecord
  # Retries after a failed push: 1 m, 5 m, 30 m, 2 h, 6 h, 12 h (SPEC §8.2).
  RETRY_SCHEDULE = [ 1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours, 12.hours ].freeze
  # Pull-feed retention; a cursor older than this answers 410 cursor_expired.
  RETENTION = 14.days
  STATES = %w[pending delivered dead pull_only].freeze

  belongs_to :link_connection

  validates :event_id, :event_type, :body, :occurred_at, presence: true
  validates :delivery_state, inclusion: { in: STATES }

  scope :retained, -> { where(created_at: RETENTION.ago..) }
  scope :due, ->(now = Time.current) { where(delivery_state: "pending").where("next_attempt_at IS NULL OR next_attempt_at <= ?", now) }

  def document
    JSON.parse(body)
  end

  def self.prune!
    where(created_at: ...RETENTION.ago).delete_all
  end
end
