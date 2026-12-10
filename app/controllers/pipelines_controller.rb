# Owner-only: every pipeline and its stages, which owners rename, reorder,
# weigh and hide here. Archiving a pipeline follows Pipeline#archive!'s rules
# (no open deals, never the last active one).
class PipelinesController < ApplicationController
  include PipelineEditor

  before_action :require_owner
  before_action :set_pipeline, only: %i[ archive restore ]

  def index
    load_pipelines
  end

  # Saves every stage's fields, then does what the pressed button asks: move a
  # stage up or down, hide it or show it again.
  def update
    load_pipelines
    @pipeline = @pipelines.find { |pipeline| pipeline.id == params[:id].to_i } || raise(ActiveRecord::RecordNotFound)
    Stage.transaction do
      save_stages
      notice = stage_action
      redirect_to pipelines_path(anchor: dom_id(@pipeline)), notice: notice || "Saved the stages of #{@pipeline.name}.", status: :see_other
    end
  rescue ActiveRecord::RecordInvalid => e
    flash.now[:alert] = "#{e.record.name_in_database}: #{e.record.errors.full_messages.to_sentence}."
    render :index, status: :unprocessable_entity
  end

  def archive
    @pipeline.archive!
    redirect_to pipelines_path, notice: "Archived #{@pipeline.name}."
  rescue ActiveRecord::RecordInvalid
    redirect_to pipelines_path, alert: @pipeline.errors.full_messages.to_sentence
  end

  def restore
    @pipeline.restore!
    redirect_to pipelines_path, notice: "Restored #{@pipeline.name}."
  end

  private
    def set_pipeline
      @pipeline = Pipeline.find(params[:id])
    end

    def save_stages
      # Keyed by stage id: { "12" => { "name" => "Lead", ... } }
      given = params.permit(stages: %i[ name probability rotting_days ]).to_h.fetch(:stages, {})
      fields = @pipeline.stages.select { |stage| given.key?(stage.id.to_s) }
      fields.each { |stage| stage.assign_attributes(given[stage.id.to_s]) }
      # Every stage takes what was typed before any is saved, so a refused
      # form comes back with all of it.
      fields.each(&:save!)
    end

    def stage_action
      { move_up: -1, move_down: 1 }.each do |name, delta|
        next unless (stage = chosen_stage(name))

        @pipeline.move_stage!(stage, delta)
        return "Moved #{stage.name} #{delta.negative? ? "up" : "down"}."
      end
      if (stage = chosen_stage(:hide))
        stage.update!(hidden: true)
        return "Hid #{stage.name}."
      end
      if (stage = chosen_stage(:show))
        stage.update!(hidden: false)
        "#{stage.name} is showing again."
      end
    end

    def chosen_stage(name)
      @pipeline.stages.find { |stage| stage.id == params[name].to_i } if params[name].present?
    end
end
