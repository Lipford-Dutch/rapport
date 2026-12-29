module Api
  module V1
    class DealsController < BaseController
      include RecordActions

      def show
        deal = Rapport::Records.show("deal", params[:id])
        deal = deal.merge(stage_changes: Rapport::Records.deal_stage_changes(params[:id]))
        render json: { data: deal }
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
