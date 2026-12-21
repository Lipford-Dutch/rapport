module Api
  module V1
    class DealsController < BaseController
      def index
        limit, offset, cursor = parse_pagination
        result = Rapport::Records.list_result(
          "deal",
          include_all: parse_boolean(params[:include_all]),
          limit: limit,
          offset: offset,
          cursor: cursor,
          view: params[:view].presence,
          pipeline: params[:pipeline].presence,
          actor: Current.user
        )
        render_list(result, limit: limit)
      end

      def show
        deal = Rapport::Records.show("deal", params[:id])
        deal = deal.merge(stage_changes: Rapport::Records.deal_stage_changes(params[:id]))
        render json: { data: deal }
      end

      def create
        record = Rapport::Records.create("deal", json_body_attributes("deal"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }, status: :created
      end

      def update
        record = Rapport::Records.update("deal", params[:id], json_body_attributes("deal"), actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def upsert
        attrs = json_body_attributes("deal").dup
        match_by = attrs.delete("match_by") || params[:match_by].presence
        result = Rapport::Records.upsert("deal", attrs, match_by: match_by, actor: Current.user, agent_name: api_agent_name)
        status = result[:action] == "created" ? :created : :ok
        render json: { action: result[:action], data: result[:record] }, status: status
      end

      def archive
        render json: { data: Rapport::Records.archive("deal", params[:id], actor: Current.user) }
      end

      def restore
        render json: { data: Rapport::Records.restore("deal", params[:id], actor: Current.user) }
      end

      def move
        body = json_body_attributes
        stage = body["stage_key"] || body["stage"] || body["stage_id"]
        record = Rapport::Records.move_deal(params[:id], stage: stage, actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def advance
        record = Rapport::Records.advance_deal(params[:id], actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def win
        record = Rapport::Records.win_deal(params[:id], actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def lose
        body = json_body_attributes
        reason = body["reason"] || body["lost_reason"]
        record = Rapport::Records.lose_deal(params[:id], reason: reason, actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def reopen
        record = Rapport::Records.reopen_deal(params[:id], actor: Current.user, agent_name: api_agent_name)
        render json: { data: record }
      end

      def stage_changes
        render json: { data: Rapport::Records.deal_stage_changes(params[:id]) }
      end
    end
  end
end
