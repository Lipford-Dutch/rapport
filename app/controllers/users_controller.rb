class UsersController < ApplicationController
  before_action :require_owner
  before_action :set_user, only: %i[ reset_password promote demote deactivate reactivate ]

  def index
    load_users
    @new_user = User.new
  end

  def create
    @new_user = User.new(user_params.merge(role: new_user_role))
    if @new_user.save
      redirect_to users_path, notice: "Added #{@new_user.name}."
    else
      load_users
      render :index, status: :unprocessable_entity
    end
  end

  # Owners set other people's passwords here; their own, like everyone's, on
  # the account page, where the current one is asked for.
  def reset_password
    if @user == current_user
      redirect_to account_path, alert: "Change your own password here."
    elsif @user.reset_password(
      password: params[:password].to_s,
      password_confirmation: params[:password_confirmation].to_s
    )
      redirect_to users_path, notice: "Password reset for #{@user.name}."
    else
      redirect_to users_path, alert: @user.errors.full_messages.to_sentence
    end
  end

  def promote
    @user.promote!
    redirect_to users_path, notice: "#{@user.name} is now an owner.", status: :see_other
  end

  def demote
    @user.demote!
    # An owner who steps down can no longer see this page.
    redirect_to (@user == current_user ? root_path : users_path), notice: "#{@user.name} is now a member.", status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to users_path, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  def deactivate
    if @user == current_user
      redirect_to users_path, alert: "You cannot deactivate your own account."
    else
      @user.deactivate!
      redirect_to users_path, notice: "Deactivated #{@user.name}."
    end
  rescue ActiveRecord::RecordInvalid => e
    redirect_to users_path, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  def reactivate
    @user.reactivate!
    redirect_to users_path, notice: "Reactivated #{@user.name}."
  end

  private
    def load_users
      @users = User.ordered
      @active_owner_count = User.active.owners.count
    end

    def set_user
      @user = User.find(params[:id])
    end

    def user_params
      params.require(:user).permit(:name, :email_address, :password, :password_confirmation)
    end

    # Member unless the form asks for an owner; any other value is a member.
    def new_user_role
      params.dig(:user, :role) == "owner" ? "owner" : "member"
    end
end
