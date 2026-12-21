module Api
  module V1
    class MetaController < BaseController
      def me
        user = Current.user
        token = Current.api_token
        render json: {
          user: {
            id: user.id,
            name: user.name,
            email_address: user.email_address,
            role: user.role
          },
          token: {
            id: token.id,
            name: token.name,
            prefix: token.prefix,
            agent_label: token.agent_label,
            access_level: token.access_level,
            expires_at: token.expires_at&.utc&.iso8601
          },
          instance: {
            version: Rapport::VERSION,
            base_url: request.base_url,
            time_zone: Time.zone.name,
            events_epoch: Rapport::Api.events_epoch,
            currency: Rapport::Money.code
          }
        }
      end

      def schema
        render json: Rapport::Records.describe_schema(actor: Current.user, record_type: params[:record_type].presence)
      end

      def openapi
        render json: Rapport::Api::OpenapiBuilder.build(base_url: request.base_url)
      end

      def skill
        body = Rapport::Api::SkillBuilder.build(base_url: request.base_url, user: Current.user)
        render plain: body, content_type: "text/markdown; charset=utf-8"
      end
    end
  end
end
