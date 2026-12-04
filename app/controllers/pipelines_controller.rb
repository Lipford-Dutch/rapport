# Owner-only: archive a pipeline nobody uses, or bring it back. The rules
# (no open deals, never the last active pipeline) live in Pipeline#archive!.
class PipelinesController < ApplicationController
  before_action :require_owner
  before_action :set_pipeline

  def archive
    @pipeline.archive!
    redirect_to packs_path(anchor: "pipelines-heading"), notice: "Archived #{@pipeline.name}."
  rescue ActiveRecord::RecordInvalid
    redirect_to packs_path(anchor: "pipelines-heading"), alert: @pipeline.errors.full_messages.to_sentence
  end

  def restore
    @pipeline.restore!
    redirect_to packs_path(anchor: "pipelines-heading"), notice: "Restored #{@pipeline.name}."
  end

  private
    def set_pipeline
      @pipeline = Pipeline.find(params[:id])
    end
end
