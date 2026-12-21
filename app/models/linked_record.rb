# A Link (SPEC §1): one Rapport deal or company tied to one record in a
# connected app, stored as (connection, remote type, remote id, canonical
# URL), with the last preview of the remote record cached beside it.
class LinkedRecord < ApplicationRecord
  PREVIEW_STATES = %w[ok missing].freeze
  STATUSES = %w[accepted pending].freeze

  belongs_to :link_connection
  belongs_to :subject, polymorphic: true
  belongs_to :created_by, class_name: "User", optional: true

  validates :subject_type, inclusion: { in: Rapport::Link::LINKABLE_TYPES }
  validates :remote_app, format: { with: /\A[a-z][a-z0-9-]{1,31}\z/ }
  validates :remote_type, format: { with: /\A[a-z][a-z0-9_]{1,31}\z/ }
  validates :remote_id, format: { with: /\A[A-Za-z0-9_-]{1,64}\z/ }
  validates :remote_url, presence: true, length: { maximum: 2048 }
  validates :remote_title, length: { maximum: 200 }
  validates :preview_state, inclusion: { in: PREVIEW_STATES }, allow_nil: true
  validates :status, inclusion: { in: STATUSES }
  validate :remote_url_on_peer_origin

  scope :ordered, -> { order(:created_at, :id) }
  scope :accepted, -> { where(status: "accepted") }
  scope :pending, -> { where(status: "pending") }

  def accepted?
    status == "accepted"
  end

  def pending?
    status == "pending"
  end

  def approve!(by: Current.user)
    update!(status: "accepted", created_by: created_by || by)
  end

  def self.for_subject(subject)
    where(subject_type: subject.class.name, subject_id: subject.id).includes(:link_connection).ordered
  end

  def preview_fresh?(now = Time.current)
    preview_fetched_at.present? && preview_fetched_at > now - preview_cache_seconds.to_i.seconds
  end

  def preview_data
    preview.is_a?(Hash) ? preview : {}
  end

  def title
    preview_data["title"].presence || remote_title.presence || remote_url
  end

  def status_text
    preview_data["status"].presence
  end

  def subtitle
    preview_data["subtitle"].presence
  end

  def progress
    data = preview_data["progress"]
    return nil unless data.is_a?(Hash) && data["total"].to_i.positive?

    [ data["done"].to_i.clamp(0, data["total"].to_i), data["total"].to_i ]
  end

  def remote_label
    "#{link_connection.peer_name} #{remote_type.humanize(capitalize: false)}"
  end

  # The cached preview as the peer sent it, or forget it was ever there.
  def store_preview!(document, cache_seconds:, now: Time.current)
    if document
      update!(preview: document.slice("type", "id", "url", "title", "status", "subtitle", "progress", "updated_at"),
        preview_state: "ok", remote_title: document["title"].to_s.truncate(200),
        preview_fetched_at: now, preview_attempted_at: now, preview_cache_seconds: cache_seconds)
    else
      update!(preview_state: "missing", preview_fetched_at: now, preview_attempted_at: now, preview_cache_seconds: cache_seconds)
    end
  end

  # Refreshed on the next look, as after an event about the remote record.
  def expire_preview!
    update_columns(preview_fetched_at: nil, preview_attempted_at: nil)
  end

  # The ref a peer event or preview uses for this link's Rapport side.
  def local_ref
    {
      app: Rapport::Link::APP,
      instance_id: LinkIdentity.instance_id,
      type: subject_type.downcase,
      id: subject_id.to_s,
      url: "#{link_connection.local_origin}#{Rails.application.routes.url_helpers.polymorphic_path(subject)}",
      title: (subject.respond_to?(:name) ? subject.name.to_s : subject.to_s).truncate(200)
    }
  end

  # The peer's record as a Link v1 record_ref.
  def remote_ref
    ref = { app: remote_app, instance_id: link_connection.peer_instance_id, type: remote_type, id: remote_id, url: remote_url }
    ref[:title] = remote_title.truncate(200) if remote_title.present?
    ref
  end

  private
    def remote_url_on_peer_origin
      return if link_connection.nil? || remote_url.blank?

      errors.add(:remote_url, "must be on #{link_connection.peer_origin}") unless link_connection.peer_url?(remote_url)
    end
end
