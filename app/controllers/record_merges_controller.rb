# Merging a duplicate contact or company into the one to keep. The record in
# the path is the duplicate; ?into= names the survivor. The page shows what
# will move and what the survivor will look like; nothing changes until the
# member ticks the confirmation and presses Merge. RecordMerge does the work.
class RecordMergesController < ApplicationController
  before_action :set_records

  def new
    @preview = merger.preview if @survivor
  rescue RecordMerge::Invalid => e
    @survivor = nil
    flash.now[:alert] = e.message
  end

  def create
    unless @survivor
      return redirect_to merge_path(@duplicate), alert: "Choose the #{noun} to keep.", status: :see_other
    end
    unless params[:confirm] == "1"
      return redirect_to merge_path(@duplicate, into: @survivor.id),
        alert: "Tick the box to confirm the merge.", status: :see_other
    end

    label = RecordMerge.label_for(@duplicate)
    merger.perform!
    redirect_to @survivor, notice: "Merged #{label} into #{RecordMerge.label_for(@survivor)}.", status: :see_other
  rescue RecordMerge::Invalid => e
    redirect_to merge_path(@duplicate, into: @survivor&.id), alert: e.message, status: :see_other
  end

  private
    def set_records
      @model = RecordMerge.model_for(params[:record_type])
      @duplicate = @model.find_by(id: params[:id])
      unless @duplicate
        if (survivor = MergedRecord.survivor_for(@model.name, params[:id]))
          redirect_to survivor, notice: "This #{noun} was already merged into #{RecordMerge.label_for(survivor)}.", status: :see_other
        else
          redirect_to polymorphic_path(@model), notice: "That #{noun} no longer exists.", status: :see_other
        end
        return
      end

      @survivor = @model.find_by(id: params[:into]) if params[:into].present?
      @candidates = @duplicate.possible_duplicates
    end

    def merger
      RecordMerge.new(survivor: @survivor, duplicate: @duplicate, by: Current.user)
    end

    def noun
      @model.model_name.human.downcase
    end
    helper_method :noun

    def merge_path(record, **params)
      record.is_a?(Contact) ? merge_contact_path(record, **params) : merge_company_path(record, **params)
    end
    helper_method :merge_path
end
