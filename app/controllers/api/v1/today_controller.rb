module Api
  module V1
    class TodayController < BaseController
      def show
        render json: Rapport::Records.today(actor: Current.user, scope: params[:scope].presence || "mine")
      end
    end
  end
end
