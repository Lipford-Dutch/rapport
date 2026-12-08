# Shows, replaces and removes a contact's photo or a company's logo. The image
# is sent as a small variant; if the variant cannot be made, the original
# (always PNG, JPEG or WebP) is sent instead.
class RecordPicturesController < ApplicationController
  include SubjectLookup

  before_action :set_subject

  def show
    return head :not_found unless @subject.picture?

    expires_in 1.year, public: false
    data, type = picture_data
    send_data data, type: type, disposition: "inline"
  end

  def update
    upload = params.dig(:picture, :image)
    unless upload.respond_to?(:original_filename)
      return redirect_to @subject, alert: "Choose an image to upload.", status: :see_other
    end

    if @subject.update(@subject.picture_name => upload)
      redirect_to @subject, notice: "#{picture_label} updated.", status: :see_other
    else
      redirect_to @subject, alert: @subject.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    @subject.picture.purge if @subject.picture?
    redirect_to @subject, notice: "#{picture_label} removed.", status: :see_other
  end

  private
    def set_subject
      @subject = find_subject
      raise ActiveRecord::RecordNotFound unless @subject.respond_to?(:picture)
    end

    def picture_label
      @subject.picture_name == :logo ? "Logo" : "Photo"
    end

    def picture_data
      variant = @subject.picture_variant.processed
      [ variant.download, variant.content_type ]
    rescue StandardError => e
      Rails.logger.warn("rapport: sending the original #{@subject.picture_name} for #{@subject.class.name} #{@subject.id}: #{e.class}: #{e.message}")
      blob = @subject.picture.blob
      [ blob.download, blob.content_type ]
    end
end
