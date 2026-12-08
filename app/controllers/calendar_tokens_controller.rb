# Rotates the signed-in member's private calendar link; the old link stops
# working at once.
class CalendarTokensController < ApplicationController
  def update
    Current.user.rotate_calendar_token!
    redirect_to tasks_path, notice: "Calendar link rotated. Subscribe again with the new link.", status: :see_other
  end
end
