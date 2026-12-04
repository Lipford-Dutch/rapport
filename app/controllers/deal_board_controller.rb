# The open-stage board for the current pipeline. A move answers with Turbo
# Streams that re-render the two columns involved.
class DealBoardController < ApplicationController
  def show
    @pipeline = Pipeline.current
    board = DealBoard.new(@pipeline)
    @stages = board.stages
    @columns = board.columns
  end

  def update
    deal = Deal.active.open.find(params[:id])
    from = deal.stage
    to = deal.pipeline.stages.find_by(id: params[:stage_id])

    if to.nil?
      deal.errors.add(:stage, "must belong to the #{deal.pipeline.name} pipeline")
    else
      begin
        deal.move_to!(to)
      rescue ActiveRecord::RecordInvalid
        to = nil
      end
    end

    board = DealBoard.new(deal.pipeline)
    @stages = board.stages
    @columns = board.columns(only: [ from, to ].compact.uniq)
    @alert = deal.errors.full_messages.to_sentence.presence
    respond_to do |format|
      format.turbo_stream { render status: (@alert ? :unprocessable_entity : :ok) }
      format.html do
        redirect_to deal_board_path, **(@alert ? { alert: @alert } : { notice: "Moved #{deal.name} to #{to.name}." }), status: :see_other
      end
    end
  end
end
