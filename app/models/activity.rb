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

  # "<Agent> · <Member>" for agent-written entries, the member's name otherwise.
  def author_label
    names = [ agent_name, user&.name ].compact
    names.any? ? names.join(" · ") : "rapport"
  end
end
