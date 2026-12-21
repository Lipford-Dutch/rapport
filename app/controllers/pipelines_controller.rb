# Owner-only: every pipeline and its stages, which owners add, rename, reorder,
# weigh and hide here. A pipeline made here belongs to no pack. Archiving one
# follows Pipeline#archive!'s rules (no open deals, never the last active one).
class PipelinesController < ApplicationController
  include PipelineEditor

  before_action :require_owner
  before_action :set_pipeline, only: %i[ archive restore make_primary ]

  def index
    load_pipelines
  end

  def create
    @new_pipeline = Pipeline.new(name: params.dig(:pipeline, :name),
      first_stage_names: params.dig(:pipeline, :stages).to_s.split(/\r?\n/))
    if @new_pipeline.save
      redirect_to pipelines_path(anchor: dom_id(@new_pipeline)), notice: "Added the pipeline #{@new_pipeline.name}.", status: :see_other
    else
      load_pipelines
      flash.now[:alert] = "The pipeline was not added: #{@new_pipeline.errors.full_messages.to_sentence}."
      render :index, status: :unprocessable_entity
    end
  end

  # Saves every stage's fields, then does what the pressed button asks: move a
  # stage up or down, hide it or show it again.
  def update
    load_pipelines
    @pipeline = @pipelines.find { |pipeline| pipeline.id == params[:id].to_i } || raise(ActiveRecord::RecordNotFound)
    Stage.transaction do
      renamed = rename_pipeline
      save_stages
      notice = stage_action || (renamed ? "Saved #{@pipeline.name} and its stages." : "Saved the stages of #{@pipeline.name}.")
      redirect_to pipelines_path(anchor: dom_id(@pipeline)), notice: notice, status: :see_other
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

  def make_primary
    if @pipeline.archived?
      redirect_to pipelines_path, alert: "Restore #{@pipeline.name} before making it the main pipeline."
    else
      @pipeline.make_primary!
      redirect_to pipelines_path, notice: "#{@pipeline.name} is now the main pipeline."
    end
  end

  private
    def set_pipeline
      @pipeline = Pipeline.find(params[:id])
    end

    # The name only; the key a pack or the app gave it never changes.
    def rename_pipeline
      name = params.dig(:pipeline, :name)
      return false if name.nil?

      @pipeline.name = name
      return false unless @pipeline.name_changed?

      @pipeline.save!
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
