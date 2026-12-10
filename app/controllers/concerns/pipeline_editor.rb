# What the Pipelines page shows, for the two controllers that render it.
module PipelineEditor
  extend ActiveSupport::Concern

  included do
    include ActionView::RecordIdentifier
  end

  private
    def load_pipelines
      @pipelines = Pipeline.ordered.includes(:stages).to_a
      @open_deal_counts = Deal.active.open.group(:stage_id).count
    end
end
