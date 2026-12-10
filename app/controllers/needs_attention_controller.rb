# Today, the page after signing in: a summary strip, then the work to do now
# (see Today) and the team's latest entries.
class NeedsAttentionController < ApplicationController
  RECENT_ACTIVITY_LIMIT = 10

  before_action :set_today

  def show
    @activities = Activity.where(system_entry: false).newest_first.includes(:user, :subject).limit(RECENT_ACTIVITY_LIMIT)
  end

  # Every open deal with no next task, a page at a time.
  def deals
    @page = Page.paginate(@today.taskless_deals, page: params[:page])
  end

  private
    def set_today
      @today = Today.new(member: Current.user, scope: params[:owner])
    end
end
