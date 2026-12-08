# Follow-up task schedules: listed, written, edited, archived and restored by
# any member. A schedule is never deleted; archiving stops it from starting.
class TaskSchedulesController < ApplicationController
  # Blank step rows the form offers after the schedule's own steps.
  BLANK_STEP_ROWS = 3

  before_action :set_schedule, only: %i[ edit update archive restore ]

  def index
    @show_archived = params[:archived] == "1"
    scope = @show_archived ? TaskSchedule.archived : TaskSchedule.active
    @schedules = scope.ordered.to_a
    @active_count = TaskSchedule.active.count
    @archived_count = TaskSchedule.archived.count
    @templates_by_key = MessageTemplate.where(key: @schedules.flat_map { |s| s.step_list.map { |step| step["template"] } }.compact.uniq).index_by(&:key)
    @running_counts = ScheduleRun.running.where(task_schedule_id: @schedules.map(&:id)).group(:task_schedule_id).count
  end

  def new
    @task_schedule = TaskSchedule.new(start_trigger: "manual", steps: [])
    set_form_options
  end

  def create
    @task_schedule = TaskSchedule.new(schedule_params)
    if @task_schedule.save
      redirect_to schedules_path, notice: "Added the schedule #{@task_schedule.name}."
    else
      set_form_options
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    set_form_options
  end

  def update
    if @task_schedule.update(schedule_params)
      redirect_to schedules_path(archived: (@task_schedule.archived? ? "1" : nil)), notice: "Saved the schedule #{@task_schedule.name}."
    else
      set_form_options
      render :edit, status: :unprocessable_entity
    end
  end

  def archive
    @task_schedule.archive!
    redirect_to schedules_path, notice: "Archived the schedule #{@task_schedule.name}. Schedules already running keep their tasks."
  end

  def restore
    @task_schedule.restore!
    redirect_to schedules_path(archived: "1"), notice: "Restored the schedule #{@task_schedule.name}."
  end

  private
    def set_schedule
      @task_schedule = TaskSchedule.find(params[:id])
    end

    def set_form_options
      @template_options = MessageTemplate.active.ordered.map { |t| [ t.name, t.key ] }
      # A step may still name an archived template; keep it selectable.
      named = @task_schedule.step_list.map { |s| s["template"] }.compact - @template_options.map(&:last)
      MessageTemplate.where(key: named).find_each { |t| @template_options << [ "#{t.name} (archived)", t.key ] }
      (named - MessageTemplate.where(key: named).pluck(:key)).each { |key| @template_options << [ "#{key} (missing)", key ] }
      @step_rows = @task_schedule.step_list + Array.new(BLANK_STEP_ROWS) { {} }
    end

    # Steps arrive as steps[][day], steps[][title], steps[][template].
    def schedule_params
      permitted = params.require(:task_schedule).permit(:name, :start_trigger, steps: %i[ day title template ])
      permitted[:steps] = Array(permitted[:steps]).map { |step| step.to_h }
      permitted
    end
end
