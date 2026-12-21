# Owner-only permanent erasure of a contact, company or deal. GET shows the
# exact impact (what will be unlinked vs permanently deleted); nothing changes
# until the owner types "DELETE <record name>" and submits POST.
class RecordErasesController < ApplicationController
  before_action :require_owner
  before_action :set_record

  def new
    @preview = eraser.preview
  end

  def create
    label = RecordErase.label_for(@record)
    eraser.perform!(confirmation: params[:confirmation])
    redirect_to polymorphic_path(@model), notice: "Permanently erased #{label}.", status: :see_other
  rescue RecordErase::Invalid => e
    @preview = eraser.preview
    flash.now[:alert] = e.message
    render :new, status: :unprocessable_entity
  rescue RecordErase::Forbidden
    refuse_as_owner_only
  end

  private
    def set_record
      @model = RecordErase.model_for(params[:record_type])
      @record = @model.find_by(id: params[:id])
      return if @record

      if %w[Contact Company].include?(@model.name) && (survivor = MergedRecord.survivor_for(@model.name, params[:id]))
        redirect_to survivor, notice: "This #{noun} was merged into #{RecordMerge.label_for(survivor)}.", status: :see_other
      elsif DomainEvent.exists?(event_type: "#{noun}.erased", subject_id: params[:id])
        redirect_to polymorphic_path(@model), notice: "That #{noun} has already been erased.", status: :see_other
      else
        redirect_to polymorphic_path(@model), notice: "That #{noun} no longer exists.", status: :see_other
      end
    end

    def eraser
      RecordErase.new(record: @record, by: Current.user)
    end

    def noun
      @model.model_name.human.downcase
    end
    helper_method :noun

    def erase_path(record)
      case record
      when Contact then erase_contact_path(record)
      when Company then erase_company_path(record)
      when Deal then erase_deal_path(record)
      end
    end
    helper_method :erase_path
end
