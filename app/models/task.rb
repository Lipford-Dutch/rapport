# Something a member has to do by a date, optionally about a contact, company or deal.
class Task < ApplicationRecord
  include EmitsDomainEvents
  include Searchable

  SUBJECT_TYPES = %w[Contact Company Deal].freeze
  RESCHEDULE_PRESETS = %w[tomorrow next_week].freeze
  ISO_DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  belongs_to :owner, class_name: "User"
  belongs_to :subject, polymorphic: true, optional: true
  # Set on a task a follow-up schedule created (see TaskSchedule).
  belongs_to :schedule_run, optional: true

  normalizes :title, with: ->(v) { v.strip }
  normalizes :template_key, with: ->(v) { v.to_s.strip.downcase.presence }

  validates :title, presence: true
  validates_length_when_changed :title, maximum: SHORT_TEXT_MAX
  validates :due_on, presence: true, unless: :invalid_due_on?
  validate :due_on_is_a_date
  validates_length_when_changed :template_key, maximum: SHORT_TEXT_MAX
  validates :subject_type, inclusion: { in: SUBJECT_TYPES }, allow_nil: true
  validate :subject_must_exist, if: -> { (new_record? || will_save_change_to_subject_type? || will_save_change_to_subject_id?) && (subject_type.present? || subject_id.present?) }
  validate :owner_must_be_active, if: -> { new_record? || will_save_change_to_owner_id? }

  scope :open, -> { where(completed_at: nil) }
  scope :done, -> { where.not(completed_at: nil) }
  scope :ordered, -> { order(:due_on, :id) }
  scope :overdue, ->(today) { open.where(due_on: ...today) }
  scope :due_on_day, ->(today) { open.where(due_on: today) }
  # Open tasks that are overdue or due today.
  scope :needs_attention, ->(today) { open.where(due_on: ..today) }

  def search_title
    title
  end

  def search_body
    ""
  end

  def done?
    completed_at.present?
  end

  def complete!
    update!(completed_at: Time.current) unless done?
    self
  end

  def reopen!
    update!(completed_at: nil) if done?
    self
  end

  # The date a one-click snooze moves a task to: tomorrow, or the Monday of
  # next week.
  def self.preset_due_on(preset, today)
    case preset.to_s
    when "tomorrow" then today + 1
    when "next_week" then today.next_week
    end
  end

  # The active message template the task's schedule step suggests, if any.
  def message_template
    return nil if template_key.blank?
    return @message_template if defined?(@message_template)

    @message_template = MessageTemplate.active.find_by(key: template_key)
  end

  def reschedule!(due_on)
    update!(due_on: due_on)
    self
  end

  def overdue?(today)
    !done? && due_on < today
  end

  def due_today?(today)
    !done? && due_on == today
  end

  def days_overdue(today)
    (today - due_on).to_i
  end

  def to_cli_hash
    {
      **Rapport::RecordLink.fields(self.class.name, id),
      id: id,
      title: title,
      due_on: due_on.iso8601,
      owner_id: owner_id,
      subject_type: subject_type,
      subject_id: subject_id,
      schedule_run_id: schedule_run_id,
      template_key: template_key,
      completed_at: completed_at&.utc&.iso8601,
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601
    }
  end

  private
    def invalid_due_on?
      raw = due_on_before_type_cast
      return false if raw.blank?
      return false if raw.is_a?(Date) || raw.is_a?(Time) || raw.is_a?(ActiveSupport::TimeWithZone)
      return false if raw.is_a?(String) && due_on.present? && ISO_DATE_FORMAT.match?(raw.strip)

      true
    end

    def due_on_is_a_date
      errors.add(:due_on, "is not a valid date") if invalid_due_on?
    end

    def subject_must_exist
      return if subject_type.present? && !SUBJECT_TYPES.include?(subject_type)

      errors.add(:subject, :required) if subject_type.blank? || subject_id.blank? || subject.nil?
    end

    def owner_must_be_active
      return if owner.nil? || owner.active?

      errors.add(:owner, "is deactivated")
    end
end
