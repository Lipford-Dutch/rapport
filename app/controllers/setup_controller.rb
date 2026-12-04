class SetupController < ApplicationController
  allow_before_setup
  allow_unauthenticated_access
  before_action :redirect_if_setup_complete
  layout "auth"

  def new
    @user = User.new
    @available_packs = Rapport::Packs::Catalog.available
    @selected_pack = "general"
  end

  def create
    @user = User.create_initial_owner(setup_params)
    if @user.nil?
      redirect_to new_session_path
    elsif @user.persisted?
      install_selected_pack(@user)
      start_new_session_for @user
      redirect_to root_path, notice: "Owner account created."
    else
      @available_packs = Rapport::Packs::Catalog.available
      @selected_pack = params[:pack_name].presence || "general"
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

    def install_selected_pack(owner)
      chosen = params[:pack_name].presence || "general"
      pack = Rapport::Packs::Catalog.find(chosen) || Rapport::Packs::Catalog.find("general")
      return unless pack

      Rapport::Packs::Installer.install(pack.dir, sample: params[:load_sample] == "1", owner: owner)
    end
end
