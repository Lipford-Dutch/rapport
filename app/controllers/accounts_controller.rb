# The signed-in member's own account: their password, and the browsers they
# are signed in on.
class AccountsController < ApplicationController
  # Guesses at the current password from a browser left signed in.
  rate_limit to: 10, within: 3.minutes, only: :update_password, by: -> { "user:#{Current.user&.id}" },
    with: -> { redirect_to account_path, alert: "Too many attempts. Try again in a few minutes.", status: :see_other }

  def show
    load_sessions
  end

  def update_password
    changed = Current.user.change_password(
      current: text_param(:current_password),
      password: text_param(:password),
      password_confirmation: text_param(:password_confirmation),
      keep: Current.session
    )
    if changed
      redirect_to account_path, notice: "Password changed. Any other browser you were signed in on is signed out.", status: :see_other
    else
      load_sessions
      render :show, status: :unprocessable_entity
    end
  end

  def sign_out_others
    count = Current.user.sessions.where.not(id: Current.session.id).delete_all
    notice = count.zero? ? "You were not signed in anywhere else." : "Signed out everywhere else."
    redirect_to account_path, notice: notice, status: :see_other
  end

  private
    def load_sessions
      @sessions = Current.user.sessions.live.order(updated_at: :desc, id: :desc).to_a
    end

    def text_param(name)
      params[name].is_a?(String) ? params[name] : ""
    end
end
