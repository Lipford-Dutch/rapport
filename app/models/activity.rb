# One entry on a record's timeline: a call, note, meeting or message written by
# a member (or by an agent on a member's behalf), or a system entry such as a
# deal's stage move, recorded as a note with system_entry set.
class Activity < ApplicationRecord
  KINDS = %w[note call meeting message].freeze
  SUBJECT_TYPES = %w[Contact Company Deal].freeze

  include Searchable

  belongs_to :subject, polymorphic: true
  belongs_to :user, optional: true

  normalizes :body, with: ->(v) { v.strip }
  normalizes :agent_name, with: ->(v) { v.strip.presence }

  before_validation { self.occurred_at ||= Time.current }

  validates :kind, inclusion: { in: KINDS }
  validates :subject_type, inclusion: { in: SUBJECT_TYPES }
  validates :body, presence: true
  validates_length_when_changed :body, maximum: LONG_TEXT_MAX
  validates_length_when_changed :agent_name, maximum: SHORT_TEXT_MAX
  validate :system_entry_unchanged, on: :update

  # Keeps the subject's last_activity_at (and the previous subject's, if moved)
  # in step with its member-written entries.
  after_save :refresh_subject_last_activity
  after_destroy :refresh_subject_last_activity

  scope :newest_first, -> { order(occurred_at: :desc, id: :desc) }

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

  # A system entry is the record of what happened to a deal; nobody edits it.
  def system_entry_unchanged
    return unless system_entry_in_database && changed?

    errors.add(:base, "This entry was written by rapport and cannot be changed")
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
