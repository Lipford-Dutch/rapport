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
    "owner_id" => { kind: :select_owner, label: "Owner", optional: true },
    "tag_list" => { kind: :text, label: "Tags", placeholder: "vip, wholesale" }
  }.freeze

  before_action :set_contact, only: %i[ show edit update archive restore ]

  def index
    prepare_list_options(Contact)

    scope = (@show_archived ? Contact.archived : Contact.active).includes(:company, :owner, :tags, avatar_attachment: :blob)
    scope = group_list(apply_list_filters(scope))
    return stream_csv(list_export(Contact, scope), "contacts") if request.format.csv?

    @page = paginate_list(scope)
    @contacts = @page.records
    @bulk_owners = User.active.order(:name, :id)
  end

  def show
    @timeline_page = Activity.timeline_page(@contact.timeline, before: params[:before])
  end

  def new
    @contact = Contact.new(company_id: params[:company_id], owner: Current.user)
  end

  def create
    @contact = Contact.new(contact_params)
    # The form offers the creating member; a request without the field gets them too.
    @contact.owner = Current.user unless params[:contact]&.key?(:owner_id)
    if @contact.save
      warn_of_duplicates(@contact)
      redirect_to @contact, notice: "Contact created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # The form's check, as the email or phone is typed.
  def duplicates
    render_duplicates(Contact.new(params.permit(:email, :phone)))
  end

  def edit
    render_inline_edit_if_requested(@contact, allowed_fields: INLINE_FIELDS, owners: helpers.owner_choices(@contact))
  end

  def update
    if @contact.update(contact_params)
      redirect_to @contact, notice: "Contact updated."
    else
      return if render_inline_error_if_requested(@contact, allowed_fields: INLINE_FIELDS, owners: helpers.owner_choices(@contact))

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
      @contact = Contact.includes(:company, :owner, :tags).find_by(id: params[:id])
      return if @contact

      if (survivor = MergedRecord.survivor_for("Contact", params[:id]))
        redirect_to survivor, notice: "This contact was merged into #{survivor.full_name}.", status: :see_other
      else
        raise ActiveRecord::RecordNotFound
      end
    end

    def contact_params
      params.require(:contact).permit(
        :first_name, :last_name, :email, :phone, :title, :company_id, :external_id, :notes, :owner_id, :tag_list, :avatar, :remove_avatar,
        custom_fields: Contact.permitted_custom_field_params
      )
    end
end
