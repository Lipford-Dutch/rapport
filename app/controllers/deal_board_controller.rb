# The open-stage board for one pipeline (?pipeline=<key>, the primary one by
# default). A move answers with Turbo Streams that re-render the two columns involved.
class DealBoardController < ApplicationController
  include PipelineSelectable

  def show
    select_pipeline
    @pipeline_views = Rapport::Views::PipelineViews.new(@pipeline, pipelines: @pipelines)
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
        redirect_to deal_board_path(pipeline_param(deal.pipeline)), **(@alert ? { alert: @alert } : { notice: "Moved #{deal.name} to #{to.name}." }), status: :see_other
      end
    end
  end
end
