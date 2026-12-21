module Api
  module V1
    class ActivitiesController < BaseController
      def index
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.list_result(
          "activity",
          include_all: parse_boolean(params[:include_all]),
          limit: limit,
          offset: offset,
          cursor: cursor,
          subject_type: params[:subject_type].presence,
          subject_id: params[:subject_id].presence,
          actor: Current.user
        )
        render_list(result, limit: limit)
      end

      def show
        activity = Rapport::Records.find_record!("activity", params[:id])
        render json: { data: Rapport::Records.activity_hash(activity) }
      end

      def create
        record = Rapport::Records.create("activity", json_body_attributes("activity"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }, status: :created
      end

      def update
        record = Rapport::Records.update("activity", params[:id], json_body_attributes("activity"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def destroy
        render json: Rapport::Records.delete_activity(params[:id], actor: Current.user)
      end

      def pin
        render json: { data: Rapport::Records.pin_activity(params[:id], actor: Current.user) }
      end

      def unpin
        render json: { data: Rapport::Records.unpin_activity(params[:id], actor: Current.user) }
      end
    end
  end
end
