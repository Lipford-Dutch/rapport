module Rapport
  module Packs
    # Plain value object representing a loaded pack folder.
    Pack = Data.define(
      :dir,
      :meta,
      :pipelines,
      :fields,
      :views,
      :templates,
      :schedules,
      :samples,
      :load_errors
    ) do
      def name
        meta.is_a?(Hash) ? meta["name"] : nil
      end

      def version
        meta.is_a?(Hash) ? meta["version"] : nil
      end

      def description
        meta.is_a?(Hash) ? meta["description"] : nil
      end

      def source_note
        meta.is_a?(Hash) ? meta["source_note"] : nil
      end

      def stage_count
        Array(pipelines).sum { |p| p.is_a?(Hash) ? Array(p["stages"]).size : 0 }
      end

      def field_count
        return 0 unless fields.is_a?(Hash)

        fields.values.sum { |list| list.is_a?(Array) ? list.size : 0 }
      end

      def view_count
        return 0 unless views.is_a?(Hash)

        views.values.sum { |list| list.is_a?(Array) ? list.size : 0 }
      end

      def template_count
        Array(templates).size
      end

      def schedule_count
        schedules.is_a?(Array) ? schedules.size : 0
      end

      def sample_count
        return 0 unless samples.is_a?(Hash)

        samples.values.sum { |entry| entry.is_a?(Hash) ? Array(entry["rows"]).size : 0 }
      end
    end
  end
end
