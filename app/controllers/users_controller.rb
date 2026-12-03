class UsersController < ApplicationController
  before_action :require_owner
  before_action :set_user, only: %i[ reset_password deactivate reactivate ]

  def index
    @users = User.ordered
    @new_user = User.new
  end

  def create
    @new_user = User.new(user_params.merge(role: "member"))
    if @new_user.save
      redirect_to users_path, notice: "Added #{@new_user.name}."
    else
      @users = User.ordered
      render :index, status: :unprocessable_entity
    end
  end

  def reset_password
    if @user.reset_password(
      password: params[:password].to_s,
      password_confirmation: params[:password_confirmation].to_s
    )
      redirect_to users_path, notice: "Password reset for #{@user.name}."
    else
      redirect_to users_path, alert: @user.errors.full_messages.to_sentence
    end
  end

  def deactivate
    if @user == current_user
      redirect_to users_path, alert: "You cannot deactivate your own account."
    else
      @user.deactivate!
      redirect_to users_path, notice: "Deactivated #{@user.name}."
    end
  end

  def reactivate
    @user.reactivate!
    redirect_to users_path, notice: "Reactivated #{@user.name}."
  end

  private
    def set_user
      @user = User.find(params[:id])
    end

    def user_params
      params.require(:user).permit(:name, :email_address, :password, :password_confirmation)
    end
end
