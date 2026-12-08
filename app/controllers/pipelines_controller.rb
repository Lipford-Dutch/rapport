# Owner-only: archive a pipeline nobody uses, or bring it back. The rules
# (no open deals, never the last active pipeline) live in Pipeline#archive!.
class PipelinesController < ApplicationController
  include ActionView::RecordIdentifier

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

  # Each stage's chance of closing as won, for the weighted forecast on Reports;
  # a blank leaves the stage without one (counted at 100%).
  def probabilities
    given = params.fetch(:probabilities, {}).permit(*@pipeline.stages.map { |s| s.id.to_s })
    Stage.transaction do
      @pipeline.stages.each do |stage|
        next unless given.key?(stage.id.to_s)

        stage.update!(probability: given[stage.id.to_s].presence)
      end
    end
    redirect_to packs_path(anchor: dom_id(@pipeline)), notice: "Saved the stage probabilities for #{@pipeline.name}."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to packs_path(anchor: dom_id(@pipeline)),
      alert: "#{e.record.name}: probability #{e.record.errors[:probability].to_sentence}."
  end

  # Days a deal may sit in each stage without a member-written activity before
  # it is flagged as rotting; a blank turns the indicator off for that stage.
  def rotting
    given = params.fetch(:rotting_days, {}).permit(*@pipeline.stages.map { |s| s.id.to_s })
    Stage.transaction do
      @pipeline.stages.each do |stage|
        next unless given.key?(stage.id.to_s)

        stage.update!(rotting_days: given[stage.id.to_s].presence)
      end
    end
    redirect_to packs_path(anchor: dom_id(@pipeline)), notice: "Saved the rotting limits for #{@pipeline.name}."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to packs_path(anchor: dom_id(@pipeline)),
      alert: "#{e.record.name}: rotting days #{e.record.errors[:rotting_days].to_sentence}."
  end

  private
    def set_pipeline
      @pipeline = Pipeline.find(params[:id])
    end
end
