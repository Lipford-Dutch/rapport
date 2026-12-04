class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: :too_many_attempts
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
