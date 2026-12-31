class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create check ]
  # Two limits: by address, and by the account being tried, so changing the
  # address (a forged X-Forwarded-For from inside the network, say) does not
  # buy more guesses at one account.
  rate_limit to: 10, within: 3.minutes, only: :create, with: :too_many_attempts, name: "address"
  rate_limit to: 10, within: 3.minutes, only: :create, with: :too_many_attempts, name: "account",
    by: -> { account_key }
  layout "auth"

  def new
    redirect_to root_path if authenticated?
  end

  def create
    user = User.authenticate_by(email_address: submitted(:email_address), password: submitted(:password))
    if user&.active?
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: "Try another email address or password."
    end
  end

  # A page that comes back from the browser's own store asks whether its person is
  # still signed in. Says no more than that, and does not count as using the session.
  def check
    person = Session.resume(cookies.signed[Session::COOKIE])&.user_id
    response.headers["Cache-Control"] = "no-store"
    render plain: person && person.to_s == params[:person] ? "yes" : "no"
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  private
    # A form field as text; anything else a client sends in its place is nothing.
    def submitted(name)
      value = params[name]
      value.is_a?(String) ? value : ""
    end

    # Requests that name no account share nothing: they count by address only.
    def account_key
      email = submitted(:email_address).strip.downcase
      email.empty? ? "address:#{request.remote_ip}" : Digest::SHA256.hexdigest(email)
    end

    def too_many_attempts
      flash.now[:alert] = "Too many sign-in attempts. Try again in a few minutes."
      render :new, status: :too_many_requests
    end
end
