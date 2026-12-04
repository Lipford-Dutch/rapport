class SearchController < ApplicationController
  FRAME_LIMIT = 20

  def show
    @query = params[:q].to_s.strip.first(200)
    Rapport::Search.ensure_built! if @query.present?

    if turbo_frame_request?
      @groups = SearchHelper.group_results(Rapport::Search.query(@query, limit: FRAME_LIMIT), per_group: 5)
      render :frame, layout: false
    else
      @groups = SearchHelper.group_results(Rapport::Search.query(@query, limit: 200))
    end
  end
end
