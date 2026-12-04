class CustomFieldsController < ApplicationController
  before_action :require_owner
  before_action :set_custom_field, only: %i[ edit update move_up move_down retire restore ]

  def index
    @record_type = CustomField.valid_record_type(params[:record_type])
    load_fields
    @new_field = CustomField.new(record_type: @record_type, field_type: "text")
  end

  def create
    @new_field = CustomField.new(create_params)
    if @new_field.save
      redirect_to custom_fields_path(record_type: @new_field.record_type), notice: "Added #{@new_field.label}."
    else
      @record_type = CustomField.valid_record_type(@new_field.record_type)
      load_fields
      render :index, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @custom_field.update(update_params)
      redirect_to custom_fields_path(record_type: @custom_field.record_type), notice: "Updated #{@custom_field.label}."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def move_up
    @custom_field.move_up!
    redirect_to custom_fields_path(record_type: @custom_field.record_type)
  end

  def move_down
    @custom_field.move_down!
    redirect_to custom_fields_path(record_type: @custom_field.record_type)
  end

  def retire
    @custom_field.retire!
    redirect_to custom_fields_path(record_type: @custom_field.record_type), notice: "Retired #{@custom_field.label}."
  end

  def restore
    @custom_field.restore!
    redirect_to custom_fields_path(record_type: @custom_field.record_type), notice: "Restored #{@custom_field.label}."
  end

  private
    def set_custom_field
      @custom_field = CustomField.find(params[:id])
    end

    def load_fields
      @active_fields = CustomField.for_record_type(@record_type).active.ordered
      @retired_fields = CustomField.for_record_type(@record_type).retired.ordered
    end

    def create_params
      params.require(:custom_field).permit(
        :record_type, :key, :label, :field_type, :group_name, :required, :options_text
      )
    end

    def update_params
      params.require(:custom_field).permit(:label, :group_name, :required, :options_text)
    end
end
