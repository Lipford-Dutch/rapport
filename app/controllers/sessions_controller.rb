class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  # Two limits: by address, and by the account being tried, so changing the
  # address (a forged X-Forwarded-For from inside the network, say) does not
  # buy more guesses at one account.
  rate_limit to: 10, within: 3.minutes, only: :create, with: :too_many_attempts, name: "address"
  rate_limit to: 10, within: 3.minutes, only: :create, with: :too_many_attempts, name: "account",
    by: -> { Digest::SHA256.hexdigest(params[:email_address].to_s.strip.downcase) }
  layout "auth"

  def new
    redirect_to root_path if authenticated?
  end

  def create
    user = User.authenticate_by(params.permit(:email_address, :password))
    if user&.active?
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: "Try another email address or password."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  private
    def too_many_attempts
      flash.now[:alert] = "Too many sign-in attempts. Try again in a few minutes."
      render :new, status: :too_many_requests
    end
end
