module Api
  module V1
    class ReportsController < BaseController
      def summary
        render json: Rapport::Records.report_summary(
          pipeline: params[:pipeline].presence,
          range: params[:range].presence || Rapport::Reports::Summary::DEFAULT_RANGE
        )
      end
    end
  end
end
