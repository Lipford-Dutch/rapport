# Logs an activity on a contact, company or deal; answers with a Turbo Stream
# that prepends the entry to the timeline and resets the composer. Members
# edit and remove their own entries (owners may remove anyone's), and anyone
# may pin an entry above its record's timeline. System entries never change.
class ActivitiesController < ApplicationController
  include SubjectLookup
  include SafeReturnPath

  before_action :set_activity, only: %i[ edit update destroy pin unpin ]
  before_action :require_editable, only: %i[ edit update ]

  def create
    @subject = find_subject
    @activity = @subject.activities.build(activity_params.merge(user: Current.user))

    if @activity.save
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to @subject, notice: "Activity logged.", status: :see_other }
      end
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
        format.html { redirect_to @subject, alert: @activity.errors.full_messages.to_sentence, status: :see_other }
      end
    end
  end

  def edit
    @return_to = safe_return_path(params[:return_to] || request.referer)
  end

  def update
    @return_to = safe_return_path(params[:return_to])
    if @activity.update(activity_params)
      redirect_to back_path, notice: "Activity updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    unless @activity.deletable_by?(Current.user)
      return redirect_back_or_to @activity.subject, alert: refusal, status: :see_other
    end

    @activity.destroy!
    redirect_back_or_to @activity.subject, notice: "Activity deleted.", status: :see_other
  end

  def pin
    change_pin { @activity.pin! }
  end

  def unpin
    change_pin { @activity.unpin! }
  end

  private
    def set_activity
      @activity = Activity.includes(:subject, :user).find(params[:id])
    end

    def require_editable
      return if @activity.editable_by?(Current.user)

      redirect_back_or_to @activity.subject, alert: refusal, status: :see_other
    end

    def refusal
      if @activity.system_entry?
        "This entry was written by rapport and cannot be changed."
      else
        "Only the member who wrote this entry can change it."
      end
    end

    def change_pin
      unless @activity.pinnable?
        return redirect_back_or_to @activity.subject, alert: refusal, status: :see_other
      end

      yield
      redirect_back_or_to @activity.subject, status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      redirect_back_or_to @activity.subject, alert: e.record.errors.full_messages.to_sentence, status: :see_other
    end

    def back_path
      @return_to || polymorphic_path(@activity.subject)
    end

    def activity_params
      params.require(:activity).permit(:kind, :body)
    end
end
