# Logs an activity on a contact, company or deal; answers with a Turbo Stream
# that prepends the entry to the timeline and resets the composer.
class ActivitiesController < ApplicationController
  include SubjectLookup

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

  private
    def activity_params
      params.require(:activity).permit(:kind, :body)
    end
end
