module Api
  module V1
    class ContactsController < BaseController
      def index
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.list_result(
          "contact",
          include_all: parse_boolean(params[:include_all]),
          limit: limit,
          offset: offset,
          cursor: cursor,
          view: params[:view].presence,
          actor: Current.user
        )
        render_list(result, limit: limit)
      end

      def show
        render json: { data: Rapport::Records.show("contact", params[:id]) }
      end

      def create
        record = Rapport::Records.create("contact", json_body_attributes("contact"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }, status: :created
      end

      def update
        record = Rapport::Records.update("contact", params[:id], json_body_attributes("contact"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def upsert
        attrs = json_body_attributes("contact").dup
        match_by = attrs.delete("match_by") || params[:match_by].presence
        result = Rapport::Records.upsert("contact", attrs, match_by: match_by, actor: Current.user, agent_name: api_agent_name)
        status = result[:action] == "created" ? :created : :ok
        render json: { action: result[:action], data: result[:record] }, status: status
      end

      def archive
        render json: { data: Rapport::Records.archive("contact", params[:id], actor: Current.user) }
      end

      def restore
        render json: { data: Rapport::Records.restore("contact", params[:id], actor: Current.user) }
      end
    end
  end
end
