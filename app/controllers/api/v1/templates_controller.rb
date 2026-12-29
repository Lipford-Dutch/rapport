module Api
  module V1
    class TemplatesController < BaseController
      skip_before_action :require_write_access!, only: :render_template

      def index
        scope = parse_boolean(params[:include_all]) ? MessageTemplate.ordered : MessageTemplate.active.ordered
        render json: { data: scope.map { |t| Rapport::Records.template_hash(t) } }
      end

      def show
        template = Rapport::Records.find_template!(params[:id])
        render json: { data: Rapport::Records.template_hash(template) }
      end

      def render_template
        body = json_body_attributes
        result = Rapport::Records.render_template(
          params[:id],
          subject_type: body["subject_type"] || params[:subject_type],
          subject_id: body["subject_id"] || params[:subject_id],
          actor: Current.user
        )
        render json: { data: result }
      end
    end
  end
end
