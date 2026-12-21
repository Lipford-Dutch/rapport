# Owner-only: workspace-wide settings stored in WorkspaceSetting. Today the
# currency amounts are written in; each further setting is one more field.
class GeneralSettingsController < ApplicationController
  before_action :require_owner

  def show
    @currency = Rapport::Money.code
  end

  def update
    @currency = settings_params[:currency].to_s
    Rapport::Money.code = @currency
    redirect_to general_settings_path, notice: "Saved. Amounts are now written in #{Rapport::Money.label(Rapport::Money.code)}.", status: :see_other
  rescue ArgumentError
    flash.now[:alert] = "Choose a currency from the list."
    render :show, status: :unprocessable_entity
  end

  private
    def settings_params
      params.require(:settings).permit(:currency)
    end
end
