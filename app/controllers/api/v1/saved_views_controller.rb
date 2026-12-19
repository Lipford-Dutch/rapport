module Api
  module V1
    class SavedViewsController < BaseController
      def index
        scope = SavedView.visible_to(Current.user).ordered
        if params[:record_type].present?
          normalized = Rapport::Records::Attributes.normalize_subject_type(params[:record_type])
          scope = scope.for_record_type(normalized)
        end
        render json: { data: scope.map { |v| serialize_view(v) } }
      end

      def show
        view = find_saved_view!(params[:id])
        render json: { data: serialize_view(view) }
      end

      private
        def find_saved_view!(id_or_key)
          parsed = Rapport::Records::Attributes.parse_id(id_or_key)
          found = parsed ? SavedView.visible_to(Current.user).find_by(id: parsed) : nil
          found ||= SavedView.visible_to(Current.user).find_by(key: id_or_key.to_s.strip.downcase)
          raise Rapport::Records::NotFound.new("Saved view '#{id_or_key}' not found") unless found

          found
        end

        def serialize_view(view)
          {
            id: view.id,
            shared: view.shared?,
            key: view.key,
            name: view.name,
            record_type: view.record_type,
            filters: view.filters,
            sort: view.sort,
            columns: view.columns,
            group_by: view.group_by,
            position: view.position,
            pack_name: view.pack_name,
            created_by_id: view.created_by_id
          }
        end
    end
  end
end
