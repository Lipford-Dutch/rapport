module RecordListable
  extend ActiveSupport::Concern

  private
    def prepare_list_options(model_class)
      @record_type = model_class.name
      @saved_views = Current.saved_views_for(@record_type)
      @active_saved_view = params[:saved_view].present? ? @saved_views.find { |v| v.key == params[:saved_view].to_s } : nil

      @show_archived = params[:archived] == "1" && @active_saved_view.nil?
      @tag_filter = Tag.normalize_name(params[:tag]).presence

      @active_filters = resolve_active_filters(@record_type)

      default_sort = @active_saved_view&.sort_field&.tr(".", ":")
      default_dir = @active_saved_view&.sort_direction
      @sort = model_class.sort_column(params[:sort].presence || default_sort)
      @direction = model_class.sort_direction(params[:dir].presence || default_dir)
      @show_last_activity = @sort == "last_activity_at" ||
        Array(@active_saved_view&.column_list).include?("last_activity_at")
      # Updated is not a default column: asked for as the sort or by a view, it shows.
      @show_updated = (params[:sort].presence || default_sort) == "updated_at" ||
        Array(@active_saved_view&.column_list).include?("updated_at")
      @grouping = @active_saved_view&.grouping

      @available_custom_fields = model_class.active_custom_fields.to_a
      requested_cols =
        if params.key?(:cols)
          Array(params[:cols]).flat_map { |c| c.to_s.split(",") }.map(&:strip).uniq
        elsif @active_saved_view
          @active_saved_view.custom_column_keys
        else
          []
        end
      @selected_custom_fields = @available_custom_fields.select { |f| requested_cols.include?(f.key) }
      @selected_column_keys = @selected_custom_fields.map(&:key)

      @available_tags = Tag.joins(:taggings)
        .where(taggings: { taggable_type: @record_type })
        .distinct
        .ordered
        .to_a
    end

    # A grouped view lists its rows group by group, in its own sort within each.
    def group_list(scope)
      @grouping ? @grouping.order(scope) : scope
    end

    # The page of rows, and for a grouped view the groups on it with their
    # counts and totals over the whole list.
    def paginate_list(scope)
      page = Page.paginate(scope, page: params[:page])
      @groups = @grouping&.groups(scope, page.records)
      page
    end

    # The list as CSV: its filter and sort, with the custom columns shown.
    def list_export(model_class, scope)
      Rapport::Importer::Export.new(model_class.name, scope, custom_fields: @selected_custom_fields)
    end

    def apply_list_filters(scope)
      filters = @active_filters.dup
      filters << { "field" => "tag", "op" => "eq", "value" => @tag_filter } if @tag_filter.present?

      sort_field = @sort.to_s.start_with?("custom:") ? "custom.#{@sort.delete_prefix('custom:')}" : @sort
      query = Rapport::Views::Query.new(
        record_type: @record_type,
        base_scope: scope,
        filters: filters,
        sort: { "field" => sort_field, "direction" => @direction }
      )
      query.relation.tap { @list_notes = query.notes }
    end

    def resolve_active_filters(record_type)
      filters =
        if params.key?(:f) || params[:f_override] == "1"
          parse_url_filters(params[:f], record_type)
        elsif @active_saved_view
          @active_saved_view.filter_list
        else
          []
        end

      if params[:add_field].present? && params[:add_op].present?
        candidate = build_filter_hash(params[:add_field], params[:add_op], params[:add_value], record_type)
        filters = filters + [ candidate ] if candidate && !filters.include?(candidate)
      end

      filters
    end

    def parse_url_filters(raw_list, record_type)
      Array(raw_list).filter_map do |encoded|
        field, op, value = encoded.to_s.split("|", 3)
        build_filter_hash(field, op, value, record_type)
      end
    end

    def build_filter_hash(field, op, value, record_type)
      f = field.to_s.strip
      o = op.to_s.strip
      v = value.to_s.strip
      return nil unless Rapport::Views::Query.valid_filter_field?(record_type, f)
      return nil unless SavedView::OPS.include?(o)
      return nil if !SavedView::VALUELESS_OPS.include?(o) && v.empty?

      entry = { "field" => f, "op" => o }
      entry["value"] = v unless SavedView::VALUELESS_OPS.include?(o)
      entry
    end
end
