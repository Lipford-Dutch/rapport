class DealsController < ApplicationController
  VIEWS = %w[open won lost archived].freeze

  before_action :set_deal, only: %i[ show edit update archive restore ]
  before_action :set_form_options, only: %i[ new edit ]

  def index
    @view = VIEWS.include?(params[:view]) ? params[:view] : "open"
    @sort = Deal.sort_column(params[:sort])
    @direction = Deal.sort_direction(params[:dir])

    scope = @view == "archived" ? Deal.archived : Deal.active.where(status: @view)
    scope = scope.includes(:contact, :company, :owner, :stage).sorted_by(@sort, @direction)
    @page = Page.paginate(scope, page: params[:page])
    @deals = @page.records
  end

  def show
    @stages = @deal.pipeline.stages.to_a
    @activities = @deal.timeline
    @tasks = @deal.open_tasks
  end

  def new
    @deal = Deal.new(
      contact_id: params[:contact_id],
      company_id: params[:company_id],
      owner: Current.user,
      stage: Pipeline.current.stages.first
    )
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
  end

  def update
    if @deal.update(deal_params.except(:stage_id))
      redirect_to @deal, notice: "Deal updated."
    else
      set_form_options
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
      @deal = Deal.includes(:contact, :company, :owner, :stage).find(params[:id])
    end

    def set_form_options
      deal = @deal
      @contacts = Contact.active.or(Contact.where(id: deal&.contact_id)).sorted_by("name")
      @companies = Company.active.or(Company.where(id: deal&.company_id)).order(:name, :id)
      @owners = User.active.or(User.where(id: deal&.owner_id)).order(:name, :id)
      @stages = (deal&.pipeline || Pipeline.current).stages
    end

    def deal_params
      params.require(:deal).permit(:name, :contact_id, :company_id, :value, :owner_id, :stage_id, :external_id)
    end
end
