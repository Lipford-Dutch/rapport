class TasksController < ApplicationController
  include SubjectLookup
  include CsvStreaming

  VIEWS = %w[open done].freeze

  before_action :set_task, only: %i[ complete reopen ]

  def index
    @view = VIEWS.include?(params[:view]) ? params[:view] : "open"
    scope = Task.includes(:owner, :subject)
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

    if @task.save
      redirect_to (@subject || tasks_path), notice: "Task added.", status: :see_other
    elsif @subject
      redirect_to @subject, alert: @task.errors.full_messages.to_sentence, status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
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
    def set_task
      @task = Task.includes(:owner, :subject).find(params[:id])
    end

    def respond_with_task(notice)
      respond_to do |format|
        format.turbo_stream { render :update, locals: { task: @task, today: Date.current } }
        format.html { redirect_back_or_to tasks_path, notice: notice, status: :see_other }
      end
    end

    def task_params
      params.require(:task).permit(:title, :due_on, :owner_id)
    end
end
