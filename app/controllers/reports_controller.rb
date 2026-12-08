# Lightweight reports for one pipeline over a period (?pipeline=, ?range=).
class ReportsController < ApplicationController
  include PipelineSelectable

  def show
    select_pipeline(allow_archived: true)
    @range = Rapport::Reports::Summary.normalize_range(params[:range])
    @report = Rapport::Reports::Summary.new(pipeline: @pipeline, range: @range)
  end
end
