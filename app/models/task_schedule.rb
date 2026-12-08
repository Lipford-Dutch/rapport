# A named follow-up cadence: a list of steps, each a day offset, a task title
# and an optional message template key. Starting it on a deal or contact makes
# one ordinary task per step (see ScheduleRun); a schedule may also start by
# itself when a deal is won or lost. Schedules are archived, never deleted.
class TaskSchedule < ApplicationRecord
  include Archivable

  START_TRIGGERS = %w[manual on_won on_lost].freeze
  # What a schedule's tasks may be about.
  SUBJECT_TYPES = %w[Contact Deal].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_-]*\z/
  STEP_KEYS = %w[day title template].freeze
  MAX_STEPS = 50
  MAX_DAY = 3650

  has_many :schedule_runs, dependent: :restrict_with_error

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :start_trigger, with: ->(v) { v.to_s.strip.downcase }
  normalizes :pack_name, with: ->(v) { v.to_s.strip.downcase.presence }

  before_validation :assign_key, on: :create
  before_validation :normalize_steps

  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
  validates_length_when_changed :key, :name, :pack_name, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates :start_trigger, inclusion: { in: START_TRIGGERS }
  validate :steps_are_valid

  scope :ordered, -> { order(:id) }
  scope :startable, -> { active.ordered }

  # The words shown for each trigger in the app.
  def self.trigger_label(trigger)
    { "manual" => "Started by hand", "on_won" => "Starts when a deal is won", "on_lost" => "Starts when a deal is lost" }.fetch(trigger.to_s, trigger.to_s)
  end

  # Starts every active schedule with this trigger on a deal that was just won
  # or lost, skipping one already running on it. Returns the new runs.
  def self.start_triggered!(deal, trigger, by: Current.user, agent_name: nil)
    active.where(start_trigger: trigger.to_s).ordered.filter_map do |schedule|
      next if schedule.running_on?(deal)

      schedule.start_for!(deal, owner: deal.owner, by: by, agent_name: agent_name)
    end
  end

  def from_pack?
    pack_name.present?
  end

  def manual?
    start_trigger == "manual"
  end

  def step_list
    Array(steps).select { |step| step.is_a?(Hash) }
  end

  def running_on?(subject)
    schedule_runs.running.where(subject: subject).exists?
  end

  # Creates a run on the deal or contact and one open task per step, due
  # start_date plus the step's day, owned by owner.
  def start_for!(subject, owner:, by: Current.user, start_date: Date.current, agent_name: nil)
    unless SUBJECT_TYPES.include?(subject.class.name)
      errors.add(:base, "A schedule can run on a deal or a contact only")
      raise ActiveRecord::RecordInvalid, self
    end
    if archived?
      errors.add(:base, "#{name} is archived; restore it first")
      raise ActiveRecord::RecordInvalid, self
    end
    if running_on?(subject)
      errors.add(:base, "#{name} is already running on #{subject_label(subject)}")
      raise ActiveRecord::RecordInvalid, self
    end

    transaction do
      run = schedule_runs.create!(subject: subject, started_by: by, started_on: start_date)
      step_list.each do |step|
        run.tasks.create!(
          title: step["title"],
          due_on: start_date + step["day"].to_i,
          owner: owner,
          subject: subject,
          template_key: step["template"].presence
        )
      end
      run.log!("Started the #{name} schedule (#{ActionController::Base.helpers.pluralize(step_list.size, 'task')})", by, agent_name: agent_name)
      run
    end
  end

  private
    def subject_label(subject)
      subject.respond_to?(:full_name) ? subject.full_name : subject.name
    end

    # A schedule made in the app gets a stable key from its name.
    def assign_key
      return if key.present?

      base = name.to_s.parameterize(separator: "_").first(SHORT_TEXT_MAX - 10)
      base = "schedule_#{base}" unless base.match?(/\A[a-z]/)
      base = base.delete_suffix("_")
      candidate = base
      suffix = 1
      while self.class.exists?(key: candidate)
        suffix += 1
        candidate = "#{base}_#{suffix}"
      end
      self.key = candidate
    end

    # Steps from a form arrive as strings: a whole-number day becomes an
    # Integer, blank templates go, and a row with neither day nor title is
    # dropped.
    def normalize_steps
      return unless steps.is_a?(Array)

      self.steps = steps.filter_map do |step|
        next step unless step.is_a?(Hash)

        step = step.to_h.transform_keys(&:to_s)
        day = step["day"]
        day = day.strip if day.is_a?(String)
        title = step["title"].is_a?(String) ? step["title"].strip : step["title"]
        next if (day.nil? || day == "") && (title.nil? || title == "")

        day = Integer(day, 10) if day.is_a?(String) && day.match?(/\A\d+\z/)
        template = step["template"].is_a?(String) ? step["template"].strip.downcase.presence : step["template"]
        { "day" => day, "title" => title, "template" => template }.merge(step.except("day", "title", "template")).compact
      end
    end

    def steps_are_valid
      unless steps.is_a?(Array)
        errors.add(:base, "Steps must be a list")
        return
      end
      errors.add(:base, "Add at least one step") if steps.empty?
      errors.add(:base, "A schedule can have at most #{MAX_STEPS} steps") if steps.size > MAX_STEPS

      steps.each_with_index do |step, i|
        label = "Step #{i + 1}"
        unless step.is_a?(Hash)
          errors.add(:base, "#{label} must be a mapping")
          next
        end
        extra = step.keys.map(&:to_s) - STEP_KEYS
        errors.add(:base, "#{label} has unknown keys: #{extra.join(', ')}") if extra.any?
        day = step["day"]
        unless day.is_a?(Integer) && day.between?(0, MAX_DAY)
          errors.add(:base, "#{label} day must be a whole number from 0 to #{MAX_DAY}")
        end
        title = step["title"]
        if !title.is_a?(String) || title.strip.empty?
          errors.add(:base, "#{label} needs a title")
        elsif title.length > SHORT_TEXT_MAX
          errors.add(:base, "#{label} title is too long (maximum is #{SHORT_TEXT_MAX} characters)")
        end
        template = step["template"]
        if !template.nil? && !(template.is_a?(String) && MessageTemplate::KEY_FORMAT.match?(template) && template.length <= SHORT_TEXT_MAX)
          errors.add(:base, "#{label} template must be a template key")
        end
      end
    end
end
