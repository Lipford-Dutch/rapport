# One start of a TaskSchedule on a deal or contact. Its tasks are ordinary
# tasks; stopping the run removes the ones still open and keeps the completed
# ones, so the record's history shows only what was done.
class ScheduleRun < ApplicationRecord
  belongs_to :task_schedule
  belongs_to :subject, polymorphic: true
  belongs_to :started_by, class_name: "User", optional: true
  has_many :tasks, dependent: :nullify

  validates :subject_type, inclusion: { in: TaskSchedule::SUBJECT_TYPES }
  validates :started_on, presence: true

  scope :not_stopped, -> { where(stopped_at: nil) }
  # Not stopped, with at least one task still open.
  scope :running, -> { not_stopped.where(id: Task.open.where.not(schedule_run_id: nil).select(:schedule_run_id)) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def stopped?
    stopped_at.present?
  end

  def running?
    !stopped? && tasks.open.exists?
  end

  # Marks the run stopped and removes its open tasks. Returns how many tasks
  # were removed.
  def stop!(by: Current.user, agent_name: nil)
    return 0 if stopped?

    transaction do
      removed = tasks.open.destroy_all.size
      update!(stopped_at: Time.current)
      log!("Stopped the #{task_schedule.name} schedule (removed #{ActionController::Base.helpers.pluralize(removed, 'open task')})", by, agent_name: agent_name)
      removed
    end
  end

  # A system entry on the record's timeline.
  def log!(body, user, agent_name: nil)
    subject.activities.create!(
      kind: "note", body: body, user: user, agent_name: agent_name,
      system_entry: true, occurred_at: Time.current
    )
  end
end
