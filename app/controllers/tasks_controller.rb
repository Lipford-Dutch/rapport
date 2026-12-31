class TasksController < ApplicationController
  include SubjectLookup
  include CsvStreaming
  include SafeReturnPath

  VIEWS = %w[open done].freeze

  before_action :set_task, only: %i[ edit update complete reopen reschedule ]

  def index
    @view = VIEWS.include?(params[:view]) ? params[:view] : "open"
    @owner = Today::SCOPES.include?(params[:owner]) ? params[:owner] : default_owner
    scope = Task.includes(:owner, :subject)
    scope = scope.where(owner: Current.user) if @owner == "mine"
    scope = @view == "done" ? scope.done.order(completed_at: :desc, id: :desc) : scope.open.ordered
    return stream_csv(Rapport::Importer::Export.new("Task", scope), "tasks-#{@view}") if request.format.csv?

    @page = Page.paginate(scope, page: params[:page])
    @tasks = @page.records
    @today = Date.current
  end

  def new
    @task = Task.new(owner: Current.user, due_on: Date.current)
  end

  def create
    @subject = find_subject
    @task = Task.new(task_params.merge(subject: @subject))
    @task.owner ||= Current.user

    if (@subject || assign_subject_choice) && @task.save
      respond_to do |format|
        # On a record's page only its task list is redrawn, so the page keeps its place.
        format.turbo_stream { @subject ? render(:create) : redirect_to(tasks_path, notice: added_notice, status: :see_other) }
        format.html { redirect_to (@subject || tasks_path), notice: added_notice, status: :see_other }
      end
    elsif @subject
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
        format.html { redirect_to @subject, alert: @task.errors.full_messages.to_sentence, status: :see_other }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @return_to = safe_return_path(params[:return_to] || request.referer)
  end

  def update
    @return_to = safe_return_path(params[:return_to])
    @task.assign_attributes(task_params)

    if assign_subject_choice && @task.save
      redirect_to (@return_to || tasks_path), notice: "Task updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # One-click snooze: preset=tomorrow|next_week, or a chosen due_on.
  def reschedule
    due_on = Task.preset_due_on(params[:preset], Date.current) || parse_date(params[:due_on])
    unless due_on
      return respond_to do |format|
        format.turbo_stream { head :unprocessable_entity }
        format.html { redirect_back_or_to tasks_path, alert: "Choose a new due date.", status: :see_other }
      end
    end

    @task.reschedule!(due_on)
    respond_with_task("Task moved to #{due_on.strftime('%b %-d, %Y')}.")
  end

  def complete
    @task.complete!
    respond_with_task("Task completed.")
  end

  def reopen
    @task.reopen!
    respond_with_task("Task reopened.")
  end

  private
    # A list opens on one's own tasks; a CSV link that names no owner keeps
    # meaning every task.
    def default_owner
      request.format.csv? ? "team" : "mine"
    end

    def set_task
      @task = Task.includes(:owner, :subject).find(params[:id])
    end

    # The task list opens on one's own tasks, so a task given to someone else
    # says whose list it went to.
    def added_notice
      @task.owner == Current.user ? "Task added." : "Task added for #{@task.owner.name}."
    end

    def respond_with_task(notice)
      respond_to do |format|
        format.turbo_stream do
          changed = "#{notice.delete_suffix('.')}: #{@task.title}"
          render :update, locals: { task: @task, today: Date.current, changed: changed, since: opened_at }
        end
        format.html { redirect_back_or_to tasks_path, notice: notice, status: :see_other }
      end
    end

    # When the Today page that asks was opened. At most a day back, so that a
    # page left open does not grow without end.
    def opened_at
      [ Time.iso8601(params[:since].to_s), 1.day.ago ].max
    rescue ArgumentError
      nil
    end

    def task_params
      params.require(:task).permit(:title, :due_on, :due_time, :notes, :owner_id)
    end

    # The "About" picker sends "Contact:201" (or blank for none); the class
    # comes from an allow-list, never from the parameter itself. False (with
    # the error on the task) when the chosen record does not exist.
    def assign_subject_choice
      return true unless params[:task].key?(:subject)

      choice = params[:task][:subject].to_s
      if choice.blank?
        @task.subject = nil
        return true
      end

      type, id = choice.split(":", 2)
      model = SubjectLookup::SUBJECT_PARAMS.values.find { |klass| klass.name == type }
      record = model&.find_by(id: id)
      if record
        @task.subject = record
        true
      else
        @task.valid?
        @task.errors.add(:subject, "could not be found")
        false
      end
    end

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end
end
