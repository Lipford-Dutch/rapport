class CompaniesController < ApplicationController
  include InlineEditable
  include RecordListable
  include CsvStreaming
  include DuplicateWarning

  INLINE_FIELDS = {
    "website" => { kind: :url, label: "Website" },
    "phone" => { kind: :tel, label: "Phone" },
    "address" => { kind: :textarea, label: "Address" },
    "tag_list" => { kind: :text, label: "Tags", placeholder: "partner, regional" }
  }.freeze

  before_action :set_company, only: %i[ show edit update archive restore ]

  def index
    prepare_list_options(Company)

    scope = (@show_archived ? Company.archived : Company.active).includes(:tags, logo_attachment: :blob)
    scope = group_list(apply_list_filters(scope))
    return stream_csv(list_export(Company, scope), "companies") if request.format.csv?

    @page = paginate_list(scope)
    @companies = @page.records
  end

  def show
    @contacts = @company.contacts.active.with_attached_avatar.sorted_by("name", "asc")
    @activity_scope = params[:scope] == "direct" ? "direct" : "all"
    timeline_scope = @activity_scope == "all" ? @company.rolled_up_timeline : @company.timeline
    @timeline_page = Activity.timeline_page(timeline_scope, before: params[:before])
  end

  def new
    @company = Company.new
  end

  def create
    @company = Company.new(company_params)
    if @company.save
      warn_of_duplicates(@company)
      redirect_to @company, notice: "Company created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # The form's check, as the name, website or phone is typed.
  def duplicates
    render_duplicates(Company.new(params.permit(:name, :website, :phone)))
  end

  def edit
    render_inline_edit_if_requested(@company, allowed_fields: INLINE_FIELDS)
  end

  def update
    if @company.update(company_params)
      redirect_to @company, notice: "Company updated."
    else
      return if render_inline_error_if_requested(@company, allowed_fields: INLINE_FIELDS)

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
      @company = Company.includes(:tags).find_by(id: params[:id])
      return if @company

      if (survivor = MergedRecord.survivor_for("Company", params[:id]))
        redirect_to survivor, notice: "This company was merged into #{survivor.name}.", status: :see_other
      else
        raise ActiveRecord::RecordNotFound
      end
    end

    def company_params
      params.require(:company).permit(
        :name, :website, :phone, :address, :external_id, :notes, :tag_list, :logo, :remove_logo,
        custom_fields: Company.permitted_custom_field_params
      )
    end
end
