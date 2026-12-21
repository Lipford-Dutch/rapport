module Api
  module V1
    class CompaniesController < BaseController
      def index
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.list_result(
          "company",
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
        render json: { data: Rapport::Records.show("company", params[:id]) }
      end

      def create
        record = Rapport::Records.create("company", json_body_attributes("company"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }, status: :created
      end

      def update
        record = Rapport::Records.update("company", params[:id], json_body_attributes("company"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def upsert
        attrs = json_body_attributes("company").dup
        match_by = attrs.delete("match_by") || params[:match_by].presence
        result = Rapport::Records.upsert("company", attrs, match_by: match_by, actor: Current.user, agent_name: api_agent_name)
        status = result[:action] == "created" ? :created : :ok
        render json: { action: result[:action], data: result[:record] }, status: status
      end

      def archive
        render json: { data: Rapport::Records.archive("company", params[:id], actor: Current.user) }
      end

      def restore
        render json: { data: Rapport::Records.restore("company", params[:id], actor: Current.user) }
      end

      def timeline
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.company_timeline(params[:id], limit: limit, offset: offset, cursor: cursor)
        render_list(result, limit: limit)
      end
    end
  end
end
