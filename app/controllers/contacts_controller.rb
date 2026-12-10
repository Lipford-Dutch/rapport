class ContactsController < ApplicationController
  include InlineEditable
  include RecordListable
  include CsvStreaming
  include DuplicateWarning

  INLINE_FIELDS = {
    "email" => { kind: :email, label: "Email" },
    "phone" => { kind: :tel, label: "Phone" },
    "title" => { kind: :text, label: "Title" },
    "company_id" => { kind: :select_company, label: "Company" },
    "tag_list" => { kind: :text, label: "Tags", placeholder: "vip, wholesale" }
  }.freeze

  before_action :set_contact, only: %i[ show edit update archive restore ]

  def index
    prepare_list_options(Contact)

    scope = (@show_archived ? Contact.archived : Contact.active).includes(:company, :tags, avatar_attachment: :blob)
    scope = group_list(apply_list_filters(scope))
    return stream_csv(list_export(Contact, scope), "contacts") if request.format.csv?

    @page = paginate_list(scope)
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
      warn_of_duplicates(@contact)
      redirect_to @contact, notice: "Contact created."
    else
      @companies = available_companies(@contact)
      render :new, status: :unprocessable_entity
    end
  end

  # The form's check, as the email is typed.
  def duplicates
    render_duplicates(Contact.new(params.permit(:email)))
  end

  def edit
    @companies = available_companies(@contact)
    render_inline_edit_if_requested(@contact, allowed_fields: INLINE_FIELDS, companies: @companies)
  end

  def update
    if @contact.update(contact_params)
      redirect_to @contact, notice: "Contact updated."
    else
      @companies = available_companies(@contact)
      return if render_inline_error_if_requested(@contact, allowed_fields: INLINE_FIELDS, companies: @companies)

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
      @contact = Contact.includes(:company, :tags).find(params[:id])
    end

    def available_companies(contact)
      scope = Company.active
      scope = scope.or(Company.where(id: contact.company_id)) if contact.company_id.present?
      scope.order(:name, :id)
    end

    def contact_params
      params.require(:contact).permit(
        :first_name, :last_name, :email, :phone, :title, :company_id, :external_id, :notes, :tag_list, :avatar, :remove_avatar,
        custom_fields: Contact.permitted_custom_field_params
      )
    end
end
