# The three-step CSV import: upload and record type, column mapping, then a
# dry run to confirm. The work is done by Rapport::Importer, as in bin/rapport.
class ImportsController < ApplicationController
  RECORD_TYPES = Rapport::Importer::Mapping::RECORD_TYPES
  LIST_PATHS = { "Contact" => :contacts_path, "Company" => :companies_path, "Deal" => :deals_path }.freeze

  before_action :sweep_abandoned_uploads
  around_action :hold_upload, except: %i[ new create ]

  def new
    @record_type = RECORD_TYPES.include?(params[:record_type]) ? params[:record_type] : "Contact"
  end

  def create
    @record_type = RECORD_TYPES.include?(params[:record_type]) ? params[:record_type] : "Contact"
    file = params[:file]
    return reject_upload("Choose a CSV file to upload.") unless file.respond_to?(:read)

    discard_upload
    upload = Rapport::Importer::Upload.store(file, record_type: @record_type, filename: file.original_filename)
    session[:import_token] = upload.token
    redirect_to mapping_import_path, status: :see_other
  rescue Rapport::Importer::CsvFile::Error => e
    reject_upload(e.message)
  end

  def mapping
    @mapping = @upload.mapping
  end

  def update_mapping
    chosen = params.fetch(:columns, {})
    columns = @upload.csv.headers.each_with_index.to_h { |header, i| [ header, chosen[i.to_s].to_s ] }
    @mapping = Rapport::Importer::Mapping.new(@upload.record_type, columns)

    if @mapping.valid?
      @upload.mapping = @mapping
      redirect_to preview_import_path, status: :see_other
    else
      render :mapping, status: :unprocessable_entity
    end
  end

  def preview
    @mapping = @upload.mapping
    return redirect_to(mapping_import_path, alert: @mapping.errors.to_sentence) unless @mapping.valid?

    @report = Rapport::Importer::Preview.new(@upload.csv, @mapping, user: Current.user).call
  end

  def run
    mapping = @upload.mapping
    return redirect_to(mapping_import_path, alert: mapping.errors.to_sentence) unless mapping.valid?

    claimed = @upload.claim
    return redirect_already_started unless claimed

    begin
      session.delete(:import_token)
      @report = Rapport::Importer::Runner.new(claimed.csv, mapping, user: Current.user).call
      @record_type = claimed.record_type
      @filename = claimed.filename
    ensure
      claimed.destroy
    end
    render :done
  rescue Errno::ENOENT
    redirect_already_started
  end

  def destroy
    record_type = @upload.record_type
    discard_upload
    redirect_to list_path_for(record_type), notice: "Import cancelled.", status: :see_other
  end

  private
    def sweep_abandoned_uploads
      Rapport::Importer::Upload.sweep
    end

    # For the whole request, so no sweep removes the upload while it is in use.
    def hold_upload
      Rapport::Importer::Upload.hold(session[:import_token]) do |upload|
        next redirect_to(new_import_path, alert: "Upload a CSV file to start an import.") unless upload

        @upload = upload
        yield
      end
    end

    def discard_upload
      Rapport::Importer::Upload.find(session.delete(:import_token))&.destroy
    end

    def redirect_already_started
      session.delete(:import_token)
      redirect_to new_import_path, alert: "That import has already been started.", status: :see_other
    end

    def reject_upload(message)
      flash.now[:alert] = message
      render :new, status: :unprocessable_entity
    end

    def list_path_for(record_type)
      public_send(LIST_PATHS.fetch(record_type, :contacts_path))
    end
    helper_method :list_path_for
end
