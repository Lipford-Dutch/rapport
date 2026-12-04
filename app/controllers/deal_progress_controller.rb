# Stage moves and outcomes from a deal's page. The rules live in Deal.
class DealProgressController < ApplicationController
  before_action :set_deal

  def move
    stage = @deal.pipeline.stages.find_by(id: params[:stage_id]) || Stage.find_by(id: params[:stage_id])
    return redirect_to(@deal, alert: "Choose a stage.", status: :see_other) unless stage

    progress("Moved to #{stage.name}.") { @deal.move_to!(stage) }
  end

  def advance
    progress { @deal.advance! }
  end

  def win
    progress("Marked as won.") { @deal.win! }
  end

  def lose
    progress("Marked as lost.") { @deal.lose!(reason: params[:lost_reason].to_s) }
  end

  def reopen
    progress("Reopened.") { @deal.reopen! }
  end

  private
    def set_deal
      @deal = Deal.find(params[:id])
    end

    def progress(notice = nil)
      yield
      redirect_to @deal, notice: notice || "Moved to #{@deal.stage.name}.", status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to @deal, alert: @deal.errors.full_messages.to_sentence, status: :see_other
    end
end
