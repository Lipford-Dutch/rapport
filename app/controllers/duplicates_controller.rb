# Lists likely duplicate pairs of contacts or companies, strongest matches
# first, with actions to open the merge preview or mark a pair as not duplicates.
class DuplicatesController < ApplicationController
  before_action :set_record_type

  def index
    @page = Rapport::DuplicatesFinder.find(@record_type, page: params[:page])
    @pairs = @page.records
  end

  def dismiss
    first_id = params[:first_id].to_i
    second_id = params[:second_id].to_i

    if first_id > 0 && second_id > 0 && first_id != second_id
      DismissedDuplicate.dismiss!(
        record_type: @record_type,
        first_id: first_id,
        second_id: second_id,
        by: Current.user
      )
      redirect_to duplicates_path(record_type: @record_type_param, page: params[:page].presence),
        notice: "Marked as not duplicates.", status: :see_other
    else
      redirect_to duplicates_path(record_type: @record_type_param),
        alert: "Could not dismiss that pair.", status: :see_other
    end
  end

  private
    def set_record_type
      @record_type_param = params[:record_type].to_s
      @record_type =
        case @record_type_param
        when "contacts" then "Contact"
        when "companies" then "Company"
        else raise ActionController::RoutingError, "Not Found"
        end
    end
end
