# The pipeline a deal page works in, from ?pipeline=<key>: the active
# pipelines for the tabs, and the chosen one (the primary pipeline by default).
module PipelineSelectable
  extend ActiveSupport::Concern

  included do
    helper_method :pipeline_param
  end

  private
    # allow_archived: an archived pipeline named in the URL stays readable.
    def select_pipeline(key = params[:pipeline], allow_archived: false)
      @pipelines = Pipeline.active.ordered.to_a
      key = key.to_s
      chosen = @pipelines.find { |p| p.key == key }
      chosen ||= Pipeline.archived.find_by(key: key) if allow_archived && key.present?
      @pipeline = chosen || @pipelines.first || Pipeline.current
    end

    # The URL parameter that keeps the chosen pipeline; none for the primary one.
    def pipeline_param(pipeline = @pipeline)
      primary = @pipelines ? @pipelines.first : Pipeline.current
      pipeline.nil? || pipeline == primary ? {} : { pipeline: pipeline.key }
    end
end
