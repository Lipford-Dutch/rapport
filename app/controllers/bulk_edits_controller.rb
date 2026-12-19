# The bar above a contacts, companies or deals list: one change to every row
# picked. The work is BulkEdit's; this returns to the list it came from.
class BulkEditsController < ApplicationController
  include SafeReturnPath

  MAX_SKIPPED_SHOWN = 5

  def create
    result = BulkEdit.new(
      record_type: params[:record_type],
      ids: params[:ids],
      action: params[:bulk_action],
      tag: params[:tag],
      owner_id: params[:owner_id],
      stage_id: params[:stage_id]
    ).perform

    flash[:notice] = result.summary
    if result.skipped.any?
      details = result.skipped_details
      shown = details.first(MAX_SKIPPED_SHOWN)
      shown << "and #{details.size - shown.size} more" if details.size > shown.size
      flash[:alert] = "Skipped: #{shown.join("; ")}"
    end
    redirect_to return_path, status: :see_other
  rescue BulkEdit::Invalid => e
    redirect_to return_path, alert: e.message, status: :see_other
  end

  private
    def return_path
      fallback = BulkEdit::MODELS.key?(params[:record_type].to_s) ? "/#{params[:record_type]}" : root_path
      safe_return_path(params[:return_to]) || fallback
    end
end
