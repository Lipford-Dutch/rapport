class SavedViewsController < ApplicationController
  before_action :set_saved_view, only: %i[ edit update ]

  def new
    record_type = SavedView::RECORD_TYPES.include?(params[:record_type]) ? params[:record_type] : "Contact"
    filters = parse_filter_strings(params[:f])
    if params[:tag].present?
      filters << { "field" => "tag", "op" => "eq", "value" => Tag.normalize_name(params[:tag]) }
    end
    # A deal view remembers the pipeline it was saved from.
    if record_type == "Deal" && (pipeline = Pipeline.find_by(key: params[:pipeline].to_s))
      filters.unshift({ "field" => "pipeline", "op" => "eq", "value" => pipeline.key })
    end

    sort_field = params[:sort].to_s.tr(":", ".").presence
    sort = sort_field ? { "field" => sort_field, "direction" => (params[:dir] == "desc" ? "desc" : "asc") } : {}
    columns = Array(params[:cols]).map { |c| c.to_s.start_with?("custom.") ? c.to_s : "custom.#{c}" }

    @saved_view = SavedView.new(
      record_type: record_type,
      filters: filters,
      sort: sort,
      columns: columns
    )
  end

  def create
    @saved_view = SavedView.new(build_attributes)
    if @saved_view.save
      redirect_to list_path_for(@saved_view), notice: "Saved view created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @saved_view.update(build_attributes.except(:record_type))
      redirect_to list_path_for(@saved_view), notice: "Saved view updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_saved_view
      @saved_view = SavedView.find(params[:id])
    end

    def saved_view_params
      params.require(:saved_view).permit(
        :record_type, :name, :sort_field, :sort_direction,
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
        columns: Array(permitted[:columns]).reject(&:blank?)
      }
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

    def list_path_for(view)
      case view.record_type
      when "Contact" then contacts_path(saved_view: view.key)
      when "Company" then companies_path(saved_view: view.key)
      when "Deal" then deals_path(saved_view: view.key, **pipeline_of(view))
      else root_path
      end
    end
end
