# Owner-only: workspace-wide settings stored in WorkspaceSetting: the currency
# amounts are written in, and the business name and phone that message
# templates fill in. Each section of the page saves on its own.
class GeneralSettingsController < ApplicationController
  before_action :require_owner
  before_action :load_settings

  def show
  end

  def update
    business_section? ? update_business : update_currency
  end

  private
    def load_settings
      @currency = Rapport::Money.code
      @business_name = Rapport::Templates::Business.name
      @business_phone = Rapport::Templates::Business.phone
    end

    def update_currency
      @currency = settings_params[:currency].to_s
      Rapport::Money.code = @currency
      redirect_to general_settings_path, notice: "Saved. Amounts are now written in #{Rapport::Money.label(Rapport::Money.code)}.", status: :see_other
    rescue ArgumentError
      flash.now[:alert] = "Choose a currency from the list."
      render :show, status: :unprocessable_entity
    end

    def update_business
      @business_name = settings_params[:business_name].to_s
      @business_phone = settings_params[:business_phone].to_s
      errors = Rapport::Templates::Business.update(name: @business_name, phone: @business_phone)
      if errors.empty?
        redirect_to general_settings_path, notice: "Saved. Templates now fill in the business name and phone.", status: :see_other
      else
        flash.now[:alert] = errors.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    def business_section?
      settings_params.key?(:business_name) || settings_params.key?(:business_phone)
    end

    def settings_params
      params.require(:settings).permit(:currency, :business_name, :business_phone)
    end
end
