class SetupController < ApplicationController
  allow_before_setup
  allow_unauthenticated_access
  before_action :redirect_if_setup_complete
  layout "auth"

  def new
    @user = User.new
  end

  def create
    @user = User.create_initial_owner(setup_params)
    if @user.nil?
      redirect_to new_session_path
    elsif @user.persisted?
      start_new_session_for @user
      redirect_to root_path, notice: "Owner account created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    def redirect_if_setup_complete
      redirect_to new_session_path if User.exists?
    end

    def setup_params
      params.require(:user).permit(:name, :email_address, :password, :password_confirmation)
    end
end
