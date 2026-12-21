class SavedViewsController < ApplicationController
  before_action :set_saved_view, only: %i[ edit update destroy duplicate ]

  def new
    record_type = SavedView::RECORD_TYPES.include?(params[:record_type]) ? params[:record_type] : "Contact"
    filters = parse_filter_strings(params[:f])
    if params[:tag].present?
      filters << { "field" => "tag", "op" => "eq", "value" => Tag.normalize_name(params[:tag]) }
    end
    if record_type == "Deal" && %w[open won lost].include?(params[:status])
      filters.unshift({ "field" => "status", "op" => "eq", "value" => params[:status] })
    end
    # A deal view remembers the pipeline it was saved from.
    if record_type == "Deal" && (pipeline = Pipeline.find_by(key: params[:pipeline].to_s))
      filters.unshift({ "field" => "pipeline", "op" => "eq", "value" => pipeline.key })
    end

    sort_field = params[:sort].to_s.tr(":", ".").presence
    sort = sort_field ? { "field" => sort_field, "direction" => (params[:dir] == "desc" ? "desc" : "asc") } : {}
    columns = Rapport::Views::Columns.normalize(record_type, params[:cols])

    @saved_view = SavedView.new(
      record_type: record_type,
      filters: filters,
      sort: sort,
      columns: columns
    )
    prepare_form_data
    # A blank view (from the sidebar) can switch record type; one saved from a
    # list keeps the list's filters, so its type is fixed.
    @type_switchable = filters.empty? && sort.empty? && columns.empty?
  end

  def create
    @saved_view = SavedView.new(build_attributes.merge(created_by: Current.user))
    if @saved_view.save
      redirect_to list_path_for(@saved_view), notice: "Saved view created."
    else
      prepare_form_data
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    prepare_form_data
  end

  def update
    if @saved_view.update(build_attributes.except(:record_type))
      redirect_to list_path_for(@saved_view), notice: "Saved view updated."
    else
      prepare_form_data
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @saved_view.destroy!
    redirect_to list_root_for(@saved_view), notice: "Deleted the view #{@saved_view.name}."
  end

  def duplicate
    copy = @saved_view.duplicate
    copy.created_by = Current.user
    if copy.save
      redirect_to edit_saved_view_path(copy), notice: "Duplicated as #{copy.name}."
    else
      redirect_back_or_to edit_saved_view_path(@saved_view), alert: "Could not duplicate the view: #{copy.errors.full_messages.to_sentence}"
    end
  end

  private
    def set_saved_view
      @saved_view = SavedView.visible_to(Current.user).find(params[:id])
      return if action_name == "duplicate" || @saved_view.manageable_by?(Current.user)

      refuse_as_owner_only("Only the member who made this view, or an owner, can change it. You can duplicate it and change your copy.",
        title: "You cannot change this view")
    end

    def prepare_form_data
      pipeline_key = pipeline_of(@saved_view)[:pipeline]
      pipeline = pipeline_key ? Pipeline.find_by(key: pipeline_key) : nil
      @filter_schema = Rapport::Views::FieldTypes.schema_for(@saved_view.record_type, pipeline: pipeline)
      @default_columns = Rapport::Views::Columns.default_for(@saved_view.record_type)
      shown = @saved_view.column_list.any? ? @saved_view.column_list : @default_columns
      @column_choices = Rapport::Views::Columns.ordered_choices(@saved_view.record_type, shown)
    end

    def saved_view_params
      params.require(:saved_view).permit(
        :record_type, :name, :shared, :sort_field, :sort_direction, :group_by,
        columns: [],
        filters: %i[ field op value ]
      )
    end

    def build_attributes
      permitted = saved_view_params
      attrs = {
        record_type: permitted[:record_type],
        name: permitted[:name],
        filters: Array(permitted[:filters]).map { |f| f.to_h },
        columns: Array(permitted[:columns]).reject(&:blank?),
        group_by: permitted[:group_by].presence
      }
      # Sharing is opt-in. An owner editing a team view cannot make it private.
      attrs[:shared] = true if %w[1 true].include?(permitted[:shared].to_s)
      if permitted[:sort_field].present?
        attrs[:sort] = {
          "field" => permitted[:sort_field],
          "direction" => permitted[:sort_direction].presence || "asc"
        }
      else
        attrs[:sort] = {}
      end
      attrs
    end

    def parse_filter_strings(raw_list)
      Array(raw_list).filter_map do |encoded|
        field, op, value = encoded.to_s.split("|", 3)
        next if field.blank? || op.blank?

        entry = { "field" => field, "op" => op }
        entry["value"] = value if value.present?
        entry
      end
    end

    def pipeline_of(view)
      key = view.filter_list.find { |f| f["field"] == "pipeline" && f["op"] == "eq" }&.dig("value")
      key ? { pipeline: key } : {}
    end

    # The list a deleted view lived on, without it.
    def list_root_for(view)
      case view.record_type
      when "Contact" then contacts_path
      when "Company" then companies_path
      when "Deal" then deals_path(**pipeline_of(view))
      else root_path
      end
    end

    def list_path_for(view)
      case view.record_type
      when "Contact" then contacts_path(saved_view: view.key)
      when "Company" then companies_path(saved_view: view.key)
      when "Deal" then deals_path(saved_view: view.key, **pipeline_of(view))
      else root_path
      end
    end
end
