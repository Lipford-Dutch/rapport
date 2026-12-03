class CompaniesController < ApplicationController
  before_action :set_company, only: %i[ show edit update archive restore ]

  def index
    @show_archived = params[:archived] == "1"
    @sort = Company.sort_column(params[:sort])
    @direction = Company.sort_direction(params[:dir])

    scope = (@show_archived ? Company.archived : Company.active).sorted_by(@sort, @direction)
    @page = Page.paginate(scope, page: params[:page])
    @companies = @page.records
  end

  def show
    @contacts = @company.contacts.active.sorted_by("name", "asc")
  end

  def new
    @company = Company.new
  end

  def create
    @company = Company.new(company_params)
    if @company.save
      redirect_to @company, notice: "Company created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @company.update(company_params)
      redirect_to @company, notice: "Company updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def archive
    @company.archive!
    redirect_to @company, notice: "Company archived."
  end

  def restore
    @company.restore!
    redirect_to @company, notice: "Company restored."
  end

  private
    def set_company
      @company = Company.find(params[:id])
    end

    def company_params
      params.require(:company).permit(:name, :website, :phone, :address, :external_id, :notes)
    end
end
