module Api
  module V1
    module RecordActions
      def index
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.list_result(
          record_type,
          include_all: parse_boolean(params[:include_all]),
          limit: limit,
          offset: offset,
          cursor: cursor,
          view: params[:view].presence,
          pipeline: record_type == "deal" ? params[:pipeline].presence : nil,
          actor: Current.user
        )
        render_list(result, limit: limit)
      end

      def show
        render json: { data: Rapport::Records.show(record_type, params[:id]) }
      end

      def create
        record = Rapport::Records.create(record_type, json_body_attributes(record_type), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }, status: :created
      end

      def update
        record = Rapport::Records.update(record_type, params[:id], json_body_attributes(record_type), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def upsert
        attrs = json_body_attributes(record_type).dup
        match_by = attrs.delete("match_by") || params[:match_by].presence
        result = Rapport::Records.upsert(record_type, attrs, match_by: match_by, actor: Current.user, agent_name: api_agent_name)
        status = result[:action] == "created" ? :created : :ok
        render json: { action: result[:action], data: result[:record] }, status: status
      end

      def archive
        render json: { data: Rapport::Records.archive(record_type, params[:id], actor: Current.user) }
      end

      def restore
        render json: { data: Rapport::Records.restore(record_type, params[:id], actor: Current.user) }
      end

      private
        def record_type
          controller_name.singularize
        end
    end
  end
end
