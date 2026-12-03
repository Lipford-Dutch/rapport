class ContactsController < ApplicationController
  before_action :set_contact, only: %i[ show edit update archive restore ]

  def index
    @show_archived = params[:archived] == "1"
    @sort = Contact.sort_column(params[:sort])
    @direction = Contact.sort_direction(params[:dir])

    scope = (@show_archived ? Contact.archived : Contact.active).includes(:company).sorted_by(@sort, @direction)
    @page = Page.paginate(scope, page: params[:page])
    @contacts = @page.records
  end

  def show
  end

  def new
    @contact = Contact.new(company_id: params[:company_id])
    @companies = available_companies(@contact)
  end

  def create
    @contact = Contact.new(contact_params)
    if @contact.save
      redirect_to @contact, notice: "Contact created."
    else
      @companies = available_companies(@contact)
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @companies = available_companies(@contact)
  end

  def update
    if @contact.update(contact_params)
      redirect_to @contact, notice: "Contact updated."
    else
      @companies = available_companies(@contact)
      render :edit, status: :unprocessable_entity
    end
  end

  def archive
    @contact.archive!
    redirect_to @contact, notice: "Contact archived."
  end

  def restore
    @contact.restore!
    redirect_to @contact, notice: "Contact restored."
  end

  private
    def set_contact
      @contact = Contact.includes(:company).find(params[:id])
    end

    def available_companies(contact)
      scope = Company.active
      scope = scope.or(Company.where(id: contact.company_id)) if contact.company_id.present?
      scope.order(:name, :id)
    end

    def contact_params
      params.require(:contact).permit(
        :first_name, :last_name, :email, :phone, :title, :company_id, :external_id, :notes
      )
    end
end
