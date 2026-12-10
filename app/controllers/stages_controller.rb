# Owner-only: adds a stage to the end of a pipeline. The Pipelines page edits
# the rest (PipelinesController#update); a stage is hidden, never deleted.
class StagesController < ApplicationController
  include PipelineEditor

  before_action :require_owner

  def create
    pipeline = Pipeline.find(params[:pipeline_id])
    @new_stage = pipeline.stages.new(stage_params)
    @new_stage.position = pipeline.stages.maximum(:position).to_i + 1
    if @new_stage.save
      redirect_to pipelines_path(anchor: dom_id(pipeline)), notice: "Added #{@new_stage.name} to #{pipeline.name}.", status: :see_other
    else
      load_pipelines
      flash.now[:alert] = "The stage was not added: #{@new_stage.errors.full_messages.to_sentence}."
      render "pipelines/index", status: :unprocessable_entity
    end
  end

  private
    def stage_params
      params.require(:stage).permit(:name, :probability, :rotting_days)
    end
end
