# One entry on a record's timeline: a call, note, meeting or message written by
# a member (or by an agent on a member's behalf), or a system entry such as a
# deal's stage move, recorded as a note with system_entry set.
class Activity < ApplicationRecord
  KINDS = %w[note call meeting message].freeze
  MAX_PINNED = 3
  SUBJECT_TYPES = %w[Contact Company Deal].freeze
  TIMELINE_PAGE_SIZE = 25
  TimelinePage = Data.define(:records, :next_cursor)

  include Searchable
  include EmitsDomainEvents

  belongs_to :subject, polymorphic: true
  belongs_to :user, optional: true

  normalizes :body, with: ->(v) { v.strip }
  normalizes :agent_name, with: ->(v) { v.strip.presence }

  before_validation :default_occurred_at

  validates :kind, inclusion: { in: KINDS }
  validates :subject_type, inclusion: { in: SUBJECT_TYPES }
  validates :body, presence: true
  validates_length_when_changed :body, maximum: LONG_TEXT_MAX
  validates_length_when_changed :agent_name, maximum: SHORT_TEXT_MAX
  validates :link_url, format: { with: %r{\Ahttps?://[^\s]+\z} }, length: { maximum: 2048 }, allow_nil: true
  validate :occurred_at_is_a_timestamp
  validate :system_entry_unchanged, on: :update
  validate :pinned_limit, if: -> { pinned_at.present? && will_save_change_to_pinned_at? }

  # Keeps the subject's last_activity_at (and the previous subject's, if moved)
  # in step with its member-written entries.
  after_save :refresh_subject_last_activity
  after_destroy :refresh_subject_last_activity

  scope :newest_first, -> { order(occurred_at: :desc, id: :desc) }
  scope :pinned, -> { where.not(pinned_at: nil).order(pinned_at: :desc, id: :desc) }

  # Cursor-based pagination for a record's timeline (newest_first: occurred_at DESC, id DESC).
  # Uses limit + 1 to detect whether older entries remain without a separate COUNT(*).
  def self.timeline_page(scope, before: nil, limit: TIMELINE_PAGE_SIZE)
    page_size = limit.to_i.clamp(1, 100)
    rows = apply_timeline_cursor(scope, before).limit(page_size + 1).to_a
    has_more = rows.size > page_size
    records = has_more ? rows.first(page_size) : rows
    next_cursor = has_more ? timeline_cursor_for(records.last) : nil
    TimelinePage.new(records: records, next_cursor: next_cursor)
  end

  def self.timeline_cursor_for(activity)
    return nil unless activity

    "#{activity.occurred_at.utc.iso8601(6)},#{activity.id}"
  end

  def self.parse_timeline_cursor(cursor)
    return nil if cursor.blank?

    time_str, id_str = cursor.to_s.split(",", 2)
    return nil if time_str.blank? || id_str.blank? || !id_str.match?(/\A\d+\z/)

    [ Time.iso8601(time_str).utc, id_str.to_i ]
  rescue ArgumentError
    nil
  end

  def self.apply_timeline_cursor(scope, before)
    parsed = parse_timeline_cursor(before)
    return scope unless parsed

    occurred_at, id = parsed
    scope.where(
      "activities.occurred_at < ? OR (activities.occurred_at = ? AND activities.id < ?)",
      occurred_at, occurred_at, id
    )
  end

  # A member may change only an entry they wrote (or an agent wrote for them).
  def editable_by?(member)
    member.present? && !system_entry? && user_id == member.id
  end

  # Owners may also remove anyone's entry; nobody removes a system entry.
  def deletable_by?(member)
    member.present? && !system_entry? && (user_id == member.id || member.owner?)
  end

  def pinnable?
    !system_entry?
  end

  def pinned?
    pinned_at.present?
  end

  def pin!
    update!(pinned_at: Time.current) unless pinned?
    self
  end

  def unpin!
    update!(pinned_at: nil) if pinned?
    self
  end

  # System entries (stage moves, wins) are derived from the deal, so not indexed.
  def searchable?
    !system_entry?
  end

  def search_title
    kind.to_s.capitalize
  end

  def search_body
    body
  end

  def default_occurred_at
    self.occurred_at = Time.current if occurred_at.nil? && occurred_at_before_type_cast.blank?
  end

  def occurred_at_is_a_timestamp
    raw = occurred_at_before_type_cast
    return if raw.blank?
    return if occurred_at.present? && (raw.is_a?(Time) || raw.is_a?(DateTime) || raw.is_a?(ActiveSupport::TimeWithZone) || raw.is_a?(Date) || raw.is_a?(String))

    errors.add(:occurred_at, "is not a valid timestamp")
  end

  # A system entry is the record of what happened to a deal; nobody edits it.
  def system_entry_unchanged
    return unless system_entry_in_database && changed?

    errors.add(:base, "This entry was written by rapport and cannot be changed")
  end

  def pinned_limit
    others = Activity.where(subject_type: subject_type, subject_id: subject_id).where.not(pinned_at: nil).where.not(id: id).count
    return if others < MAX_PINNED

    errors.add(:base, "Only #{MAX_PINNED} entries can be pinned on a record; unpin one first")
  end

  def refresh_subject_last_activity
    if saved_change_to_subject_id? || saved_change_to_subject_type?
      previous_type = subject_type_before_last_save
      previous_id = subject_id_before_last_save
      if previous_type.present? && previous_id.present? && SUBJECT_TYPES.include?(previous_type)
        previous_type.constantize.find_by(id: previous_id)&.refresh_last_activity!
      end
    end
    subject&.refresh_last_activity! if subject.respond_to?(:refresh_last_activity!)
  end

  # "<Agent> · <Member>" for agent-written entries, the member's name otherwise.
  def author_label
    names = [ agent_name, user&.name ].compact
    names.any? ? names.join(" · ") : "rapport"
  end

  def to_cli_hash
    {
      **Rapport::RecordLink.fields(self.class.name, id, self),
      id: id,
      subject_type: subject_type,
      subject_id: subject_id,
      kind: kind,
      body: body,
      occurred_at: occurred_at.utc.iso8601,
      user_id: user_id,
      agent_name: agent_name,
      system_entry: system_entry,
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601
    }
  end
end
