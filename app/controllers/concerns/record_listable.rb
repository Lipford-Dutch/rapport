module RecordListable
  extend ActiveSupport::Concern

  private
    def prepare_list_options(model_class)
      @show_archived = params[:archived] == "1"
      @sort = model_class.sort_column(params[:sort])
      @direction = model_class.sort_direction(params[:dir])
      @tag_filter = Tag.normalize_name(params[:tag]).presence

      @available_custom_fields = model_class.active_custom_fields.to_a
      requested_cols = Array(params[:cols]).flat_map { |c| c.to_s.split(",") }.map(&:strip).uniq
      @selected_custom_fields = @available_custom_fields.select { |f| requested_cols.include?(f.key) }
      @selected_column_keys = @selected_custom_fields.map(&:key)

      @available_tags = Tag.joins(:taggings)
        .where(taggings: { taggable_type: model_class.name })
        .distinct
        .ordered
        .to_a
    end

    def apply_list_filters(scope)
      scope = scope.tagged_with(@tag_filter) if @tag_filter.present?
      scope.sorted_by(@sort, @direction)
    end
end
