module Rapport
  module Views
    # The deal views a list or board for one pipeline offers. A view a pack
    # installed belongs to that pack's pipelines when the pack has any; it is
    # left out on another pipeline, and so is a pack view that filters on
    # another pipeline or on a stage only another pipeline has. Views members
    # made are offered everywhere.
    class PipelineViews
      # pipelines: the active pipelines when the caller has them loaded.
      def initialize(pipeline, pipelines: nil)
        @pipeline = pipeline
        @pipelines = pipelines
      end

      def offer(views)
        return views unless @pipeline && views.any? { |view| view.record_type == "Deal" && view.from_pack? }

        views.select { |view| offered?(view) }
      end

      def offered?(view)
        return true unless @pipeline && view.record_type == "Deal" && view.from_pack?

        own = pack_pipelines[view.pack_name]
        return false if own.present? && own.exclude?(@pipeline.id)

        view.filter_list.none? { |filter| elsewhere?(filter) }
      end

      # The pipeline to open a pack's view in when none is asked for: the
      # pack's own, unless it owns the default one (the first of pipelines).
      def self.home_for(view, pipelines)
        return unless view&.record_type == "Deal" && view.from_pack?

        own = pipelines.select { |pipeline| pipeline.pack_name == view.pack_name }
        own.first if own.any? && own.exclude?(pipelines.first)
      end

      private
        def elsewhere?(filter)
          return false unless filter["op"] == "eq"

          value = filter["value"].to_s.strip.downcase
          case filter["field"]
          when "pipeline" then value.present? && value != @pipeline.key
          when "stage" then stage_keys.exclude?(value) && all_stage_keys.include?(value)
          else false
          end
        end

        def pack_pipelines
          @pack_pipelines ||= (@pipelines ? (@pipelines | [ @pipeline ]).map { |p| [ p.pack_name, p.id ] } : Pipeline.pluck(:pack_name, :id))
            .select(&:first).group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
        end

        def stage_keys
          @stage_keys ||= @pipeline.stages.pluck(:key)
        end

        def all_stage_keys
          @all_stage_keys ||= Stage.distinct.pluck(:key)
        end
    end
  end
end
