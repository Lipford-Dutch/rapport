module Api
  module V1
    class SearchController < BaseController
      def index
        query = params[:q].to_s
        limit = params[:limit].present? ? params[:limit].to_i : Rapport::Records::DEFAULT_SEARCH_LIMIT
        hits = Rapport::Records.search(query, limit: limit)
        render json: { data: hits, query: query }
      end
    end
  end
end
