class DealsController < ApplicationController
  include InlineEditable
  include RecordListable
  include CsvStreaming
  include PipelineSelectable

  VIEWS = %w[open won lost archived].freeze
  INLINE_FIELDS = {
    "value" => { kind: :currency, label: "Value" },
    "expected_close_on" => { kind: :date, label: "Expected close" },
    "contact_id" => { kind: :select_contact, label: "Contact" },
    "company_id" => { kind: :select_company, label: "Company" },
    "owner_id" => { kind: :select_owner, label: "Owner" },
    "tag_list" => { kind: :text, label: "Tags", placeholder: "renewal, strategic" }
  }.freeze

  before_action :set_deal, only: %i[ show edit update archive restore ]
  before_action :set_form_options, only: %i[ edit ]

  def index
    prepare_list_options(Deal)
    @view = VIEWS.include?(params[:view]) ? params[:view] : "open"
    select_pipeline(saved_view_pipeline_key || params[:pipeline], allow_archived: true)
    @outcome_columns = (@active_saved_view&.column_list || []) & %w[status lost_reason closed_at]
    @show_expected_close = @sort == "expected_close_on" ||
      (@active_saved_view ? @active_saved_view.column_list.include?("expected_close_on") : @view == "open")

    scope =
      if @active_saved_view
        Deal.active
      elsif @view == "archived"
        Deal.archived
      else
        Deal.active.where(status: @view)
      end
    scope = group_list(apply_list_filters(scope.where(pipeline: @pipeline).includes(:contact, :company, :owner, :stage, :tags)))
    return stream_csv(list_export(Deal, scope), "deals-#{@view}") if request.format.csv?

    @page = paginate_list(scope)
    @deals = @page.records
  end

  def show
    @stages = @deal.pipeline.visible_stages(including: @deal.stage)
    @activities = @deal.timeline
    @tasks = @deal.open_tasks
  end

  def new
    select_pipeline
    @deal = Deal.new(
      contact_id: params[:contact_id],
      company_id: params[:company_id],
      owner: Current.user,
      stage: @pipeline.offered_stages.first
    )
    set_form_options
  end

  def create
    @deal = Deal.new(deal_params)
    @deal.owner ||= Current.user
    if @deal.save
      redirect_to @deal, notice: "Deal created."
    else
      set_form_options
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    render_inline_edit_if_requested(
      @deal,
      allowed_fields: INLINE_FIELDS,
      contacts: @contacts,
      companies: @companies,
      owners: @owners
    )
  end

  def update
    if @deal.update(deal_params.except(:stage_id))
      redirect_to @deal, notice: "Deal updated."
    else
      set_form_options
      return if render_inline_error_if_requested(
        @deal,
        allowed_fields: INLINE_FIELDS,
        contacts: @contacts,
        companies: @companies,
        owners: @owners
      )

      render :edit, status: :unprocessable_entity
    end
  end

  def archive
    @deal.archive!
    redirect_to @deal, notice: "Deal archived."
  end

  def restore
    @deal.restore!
    redirect_to @deal, notice: "Deal restored."
  end

  private
    def set_deal
      @deal = Deal.includes(:contact, :company, :owner, :stage, :tags).find(params[:id])
    end

    def set_form_options
      deal = @deal
      @contacts = Contact.active.or(Contact.where(id: deal&.contact_id)).sorted_by("name")
      @companies = Company.active.or(Company.where(id: deal&.company_id)).order(:name, :id)
      @owners = User.active.or(User.where(id: deal&.owner_id)).order(:name, :id)
      @pipelines ||= Pipeline.active.ordered.to_a
      @pipeline = deal&.pipeline || deal&.stage&.pipeline || @pipeline || Pipeline.current
      @stages = @pipeline.visible_stages(including: deal&.stage)
    end

    # A saved view that names a pipeline (pipeline is ...) shows that pipeline.
    def saved_view_pipeline_key
      @active_saved_view&.filter_list&.find { |f| f["field"] == "pipeline" && f["op"] == "eq" }&.dig("value")
    end

    def deal_params
      params.require(:deal).permit(
        :name, :contact_id, :company_id, :value, :expected_close_on, :owner_id, :stage_id, :external_id, :tag_list,
        custom_fields: Deal.permitted_custom_field_params
      )
    end
end
