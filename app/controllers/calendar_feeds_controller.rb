# A member's open tasks as an iCalendar feed (RFC 5545) for a calendar app to
# subscribe to. The unguessable token in the link is the only credential: no
# session, and an unknown token or a deactivated member's gets a plain 404.
# It skips ApplicationController on purpose: calendar apps are not browsers,
# so neither the sign-in redirect nor the modern-browser check applies.
class CalendarFeedsController < ActionController::Base
  def show
    user = User.active.find_by(calendar_token: params[:token].to_s) if params[:token].present?
    return head :not_found unless user

    tasks = Task.open.where(owner: user).ordered.includes(:subject)
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    send_data TaskCalendar.new(user, tasks, url_options: { host: request.host, port: request.port, protocol: request.protocol }).to_ics,
              type: "text/calendar; charset=utf-8",
              disposition: "inline",
              filename: "rapport-tasks.ics"
  end
end
