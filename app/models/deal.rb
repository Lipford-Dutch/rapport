# A sale moving through the open stages of one pipeline until it is won or lost.
# Stage moves, wins, losses and reopenings are recorded on the deal's timeline.
class Deal < ApplicationRecord
  include Archivable
  include Trackable
  include HasCustomFields
  include Taggable
  include Searchable
  include HasFiles
  include Deal::Sorting
  include EmitsDomainEvents

  STATUSES = %w[open won lost].freeze
  # decimal(14, 2) holds up to 12 digits before the decimal point.
  MAX_VALUE = BigDecimal("999999999999.99")

  belongs_to :contact, optional: true
  belongs_to :company, optional: true
  belongs_to :owner, class_name: "User"
  belongs_to :pipeline
  belongs_to :stage
  has_many :stage_changes, class_name: "DealStageChange", dependent: :delete_all

  # Who the next stage change is recorded under, and the agent acting for
  # them; the signed-in member unless set.
  attr_accessor :stage_changed_by, :stage_changed_by_agent

  normalizes :name, with: ->(v) { v.strip }
  normalizes :lost_reason, :external_id, with: ->(v) { v.strip.presence }

  before_validation :assign_defaults, on: :create
  after_save :record_stage_change, if: :saved_change_to_stage_id?

  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :lost_reason, :external_id, maximum: SHORT_TEXT_MAX
  validates :status, inclusion: { in: STATUSES }
  validates :value, numericality: { greater_than_or_equal_to: 0 }
  # As with the length limits, only when the value is written: a deal saved
  # with a larger value by an earlier version can still be moved or archived.
  validates :value, numericality: { less_than_or_equal_to: MAX_VALUE, message: "is too large (the most is 999,999,999,999.99)" },
    if: -> { new_record? || will_save_change_to_value? }
  validates :external_id, uniqueness: true, allow_nil: true
  validates :contact, presence: true, on: :create
  validates :lost_reason, presence: true, if: :lost?
  validate :contact_must_exist, if: -> { contact_id.present? }
  validate :company_must_exist, if: -> { company_id.present? }
  validate :stage_in_pipeline
  validate :expected_close_on_is_a_date
  validate :stage_frozen_once_closed
  validate :put_away_while_archived, on: :update
  validate :pipeline_active, if: -> { new_record? || will_save_change_to_pipeline_id? }
  validate :owner_must_be_active, if: -> { new_record? || will_save_change_to_owner_id? }

  scope :open, -> { where(status: "open") }
  scope :won, -> { where(status: "won") }
  scope :lost, -> { where(status: "lost") }
  # Open, active deals with no open task about them.
  scope :without_next_task, -> {
    open.active.where.not(id: Task.open.where(subject_type: "Deal").select(:subject_id))
  }

  # Open, active deals whose stage sets rotting_days and whose last
  # member-written activity (or creation, when there is none) is more than that
  # many days before today. A deal is rotting from day rotting_days + 1.
  scope :rotting, ->(today = Date.current) {
    limits = Stage.with_rotting_days.pluck(:id, :rotting_days)
    next none if limits.empty?

    clauses = limits.map do |stage_id, days|
      sanitize_sql_array([ "(deals.stage_id = ? AND COALESCE(deals.last_activity_at, deals.created_at) < ?)",
                           stage_id, (today - days).in_time_zone.beginning_of_day ])
    end
    open.active.where(Arel.sql(clauses.join(" OR ")))
  }

  STATUSES.each do |name|
    define_method(:"#{name}?") { status == name }
  end

  def closed?
    won? || lost?
  end

  def next_stage
    stage&.next_stage
  end

  # Whole days, in the app's time zone, since the last member-written activity
  # (or since the deal was created when it has none).
  def days_since_activity(today = Date.current)
    reference = last_activity_at || created_at
    return 0 if reference.nil?

    [ (today - reference.in_time_zone.to_date).to_i, 0 ].max
  end

  def rotting?(today = Date.current)
    limit = stage&.rotting_days
    return false if limit.nil? || !open? || archived?

    days_since_activity(today) > limit
  end

  # Twice the stage's limit or more: the indicator turns from attention to danger.
  def badly_rotting?(today = Date.current)
    rotting?(today) && days_since_activity(today) >= 2 * stage.rotting_days
  end

  def advance!(by: Current.user, agent_name: nil)
    following = next_stage
    unless following
      errors.add(:stage, "is already the last stage")
      raise ActiveRecord::RecordInvalid, self
    end
    move_to!(following, by: by, agent_name: agent_name)
  end

  def move_to!(new_stage, by: Current.user, agent_name: nil)
    from = stage
    return true if new_stage == from

    transaction do
      self.stage_changed_by = by
      self.stage_changed_by_agent = agent_name
      update!(stage: new_stage)
      log!("Moved from #{from.name} to #{new_stage.name}", by, agent_name: agent_name)
    end
  rescue ActiveRecord::RecordInvalid
    restore_attributes(%w[stage_id])
    raise
  end

  # Winning starts every active schedule set to start on_won (losing, on_lost)
  # unless start_schedules is false, as for a deal imported already closed.
  def win!(by: Current.user, agent_name: nil, start_schedules: true)
    close!("won", nil, "Marked as won", by, agent_name: agent_name, start_schedules: start_schedules)
  end

  def lose!(reason:, by: Current.user, agent_name: nil, start_schedules: true)
    close!("lost", reason, "Marked as lost: #{reason.to_s.strip}", by, agent_name: agent_name, start_schedules: start_schedules)
  end

  def reopen!(by: Current.user, agent_name: nil)
    if open?
      errors.add(:status, "is already open")
      raise ActiveRecord::RecordInvalid, self
    end

    transaction do
      update!(status: "open", closed_at: nil, lost_reason: nil)
      log!("Reopened", by, agent_name: agent_name)
    end
  end

  def search_title
    name
  end

  def search_body
    [ contact&.full_name, company&.name, stage&.name, lost_reason, external_id, custom_and_tag_search_text ].compact_blank.join(" ")
  end

  def to_cli_hash
    {
      **Rapport::RecordLink.fields(self.class.name, id),
      id: id,
      external_id: external_id,
      name: name,
      contact_id: contact_id,
      company_id: company_id,
      value: format("%.2f", value),
      owner_id: owner_id,
      pipeline_id: pipeline_id,
      stage_id: stage_id,
      stage_key: stage.key,
      expected_close_on: expected_close_on&.iso8601,
      status: status,
      closed_at: closed_at&.utc&.iso8601,
      lost_reason: lost_reason,
      custom: sorted_custom_values,
      tags: tag_names,
      archived_at: archived_at&.utc&.iso8601,
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601,
      last_activity_at: last_activity_at&.utc&.iso8601
    }
  end

  private
    # An archived deal is put away: its stage and outcome stay as they were
    # until it is restored, on every surface.
    ARCHIVED_MESSAGE = "This deal is archived; restore it first"

    # Only archiving or restoring may accompany a stage or outcome change.
    def put_away_while_archived
      return unless archived? && !will_save_change_to_archived_at?
      return unless will_save_change_to_stage_id? || will_save_change_to_status?

      errors.add(:base, ARCHIVED_MESSAGE)
    end

    def close!(new_status, reason, entry, by, agent_name: nil, start_schedules: true)
      unless open?
        errors.add(:status, "is already #{status}; reopen the deal first")
        raise ActiveRecord::RecordInvalid, self
      end

      transaction do
        update!(status: new_status, lost_reason: reason, closed_at: Time.current)
        log!(entry, by, agent_name: agent_name)
        TaskSchedule.start_triggered!(self, "on_#{new_status}", by: by, agent_name: agent_name) if start_schedules
      end
    rescue ActiveRecord::RecordInvalid
      restore_attributes(%w[status lost_reason closed_at])
      raise
    end

    def log!(body, user, agent_name: nil)
      activities.create!(
        kind: "note",
        body: body,
        user: user,
        agent_name: agent_name,
        system_entry: true,
        occurred_at: Time.current
      )
    end

    def assign_defaults
      self.pipeline ||= stage&.pipeline
      self.company ||= contact&.company if company_id.nil?
    end

    # Every way a stage changes (the web, the board, an import, the CLI, an
    # agent) saves the deal, so this is the one place its history is written.
    def record_stage_change
      stage_changes.create!(
        from_stage_id: stage_id_before_last_save,
        to_stage_id: stage_id,
        changed_by: stage_changed_by || Current.user,
        agent_name: stage_changed_by_agent.presence,
        changed_at: previously_new_record? ? created_at : Time.current
      )
      self.stage_changed_by = self.stage_changed_by_agent = nil
    end

    # A date column quietly reads text it cannot parse as no date at all, and
    # day and month the wrong way round; refuse anything but YYYY-MM-DD.
    def expected_close_on_is_a_date
      raw = expected_close_on_before_type_cast
      return unless raw.is_a?(String) && raw.strip.present?
      return if expected_close_on.present? && ISO_DATE_FORMAT.match?(raw.strip)

      errors.add(:expected_close_on, "must be a valid date (YYYY-MM-DD)")
    end

    def contact_must_exist
      errors.add(:contact, :required) if contact.nil?
    end

    def company_must_exist
      errors.add(:company, :required) if company.nil?
    end

    def stage_in_pipeline
      return if stage.nil? || pipeline.nil?

      errors.add(:stage, "must belong to the #{pipeline.name} pipeline") unless stage.pipeline_id == pipeline_id
    end

    def pipeline_active
      errors.add(:pipeline, "#{pipeline.name} is archived; restore it to add deals to it") if pipeline&.archived?
    end

    def stage_frozen_once_closed
      return unless persisted? && will_save_change_to_stage_id? && status_in_database != "open"

      errors.add(:stage, "cannot change while the deal is #{status_in_database}; reopen it first")
    end

    def owner_must_be_active
      return if owner.nil? || owner.active?

      errors.add(:owner, "is deactivated")
    end
end
