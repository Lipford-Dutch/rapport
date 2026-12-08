# Uploads, downloads and removes the files kept on a contact, company or deal.
# A file is only ever sent as a download, in a sandbox, so an uploaded HTML or
# SVG file cannot run as a page of the app.
class RecordFilesController < ApplicationController
  include SubjectLookup

  before_action :set_subject
  before_action :set_attachment, only: %i[ show destroy ]

  def create
    uploads = Array(params.dig(:record_files, :files)).select { |u| u.respond_to?(:original_filename) }
    if uploads.empty?
      return redirect_to @subject, alert: "Choose one or more files to upload.", status: :see_other
    end

    if @subject.files.attach(uploads)
      redirect_to @subject, notice: "#{helpers.pluralize(uploads.size, 'file')} uploaded.", status: :see_other
    else
      redirect_to @subject, alert: @subject.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def show
    blob = @attachment.blob
    response.headers["Content-Security-Policy"] = "sandbox"
    # Files are at most 25 MB (HasFiles), so reading one whole is fine.
    send_data blob.download, filename: blob.filename.sanitized, disposition: "attachment", type: blob.content_type_for_serving
  end

  def destroy
    name = @attachment.filename.to_s
    @attachment.purge
    redirect_to @subject, notice: "Removed #{name}.", status: :see_other
  end

  private
    def set_subject
      @subject = find_subject or raise ActiveRecord::RecordNotFound
    end

    def set_attachment
      @attachment = @subject.files.attachments.find(params[:id])
    end
end
