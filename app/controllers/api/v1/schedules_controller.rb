module Api
  module V1
    class SchedulesController < BaseController
      def index
        scope = parse_boolean(params[:include_all]) ? TaskSchedule.ordered : TaskSchedule.active.ordered
        render json: { data: scope.map { |s| serialize_schedule(s) } }
      end

      def show
        schedule = Rapport::Records.find_schedule!(params[:id])
        render json: { data: serialize_schedule(schedule) }
      end

      def start
        body = json_body_attributes
        run = Rapport::Records.start_schedule(
          params[:id],
          subject_type: body["subject_type"],
          subject_id: body["subject_id"],
          actor: Current.user,
          owner_id: body["owner_id"],
          start_date: body["start_date"],
          agent_name: api_agent_name
        )
        render json: { data: run }, status: :created
      end

      private
        def serialize_schedule(schedule)
          {
            id: schedule.id,
            key: schedule.key,
            name: schedule.name,
            start_trigger: schedule.start_trigger,
            steps: schedule.step_list,
            pack_name: schedule.pack_name,
            archived_at: schedule.archived_at&.utc&.iso8601
          }
        end
    end
  end
end
