module Api
  module V1
    class ScheduleRunsController < BaseController
      def stop
        result = Rapport::Records.stop_schedule_run(
          params[:id],
          actor: Current.user,
          agent_name: api_agent_name
        )
        render json: { data: result }
      end
    end
  end
end
