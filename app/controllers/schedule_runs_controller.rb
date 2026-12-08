# Starting a follow-up schedule on a deal or contact, and stopping one. The
# rules live in TaskSchedule and ScheduleRun.
class ScheduleRunsController < ApplicationController
  include SubjectLookup

  def create
    subject = find_subject
    schedule = TaskSchedule.active.find_by(id: params[:task_schedule_id])
    return redirect_to(subject, alert: "Choose a schedule.", status: :see_other) unless schedule

    run = schedule.start_for!(subject, owner: schedule_owner(subject), by: Current.user)
    redirect_to subject, notice: "Started #{schedule.name}: #{helpers.pluralize(run.tasks.size, 'task')} added.", status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to subject, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  def stop
    run = ScheduleRun.includes(:task_schedule, :subject).find(params[:id])
    removed = run.stop!(by: Current.user)
    redirect_to run.subject, notice: "Stopped #{run.task_schedule.name}; removed #{helpers.pluralize(removed, 'open task')}.", status: :see_other
  end

  private
    # A deal's schedule tasks go to the deal's owner; a contact's to the member
    # starting it.
    def schedule_owner(subject)
      subject.is_a?(Deal) ? subject.owner : Current.user
    end
end
