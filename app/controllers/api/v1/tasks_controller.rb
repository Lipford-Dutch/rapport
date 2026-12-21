module Api
  module V1
    class TasksController < BaseController
      def index
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.list_result(
          "task",
          include_all: parse_boolean(params[:include_all]),
          limit: limit,
          offset: offset,
          cursor: cursor,
          actor: Current.user
        )
        render_list(result, limit: limit)
      end

      def show
        render json: { data: Rapport::Records.show("task", params[:id]) }
      end

      def create
        record = Rapport::Records.create("task", json_body_attributes("task"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }, status: :created
      end

      def update
        record = Rapport::Records.update("task", params[:id], json_body_attributes("task"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def complete
        render json: { data: Rapport::Records.complete_task(params[:id], actor: Current.user) }
      end

      def reopen
        render json: { data: Rapport::Records.reopen_task(params[:id], actor: Current.user) }
      end

      def reschedule
        body = json_body_attributes
        due_on = body["due_on"] || body["preset"]
        render json: { data: Rapport::Records.reschedule_task(params[:id], due_on: due_on, actor: Current.user) }
      end
    end
  end
end
