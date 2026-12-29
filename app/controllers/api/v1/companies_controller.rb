module Api
  module V1
    class CompaniesController < BaseController
      include RecordActions

      def timeline
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.company_timeline(params[:id], limit: limit, offset: offset, cursor: cursor)
        render_list(result, limit: limit)
      end
    end
  end
end
