module Api
  module V1
    # Multipart upload, listing, sandboxed download, and deletion of files
    # attached to a contact, company, or deal.
    class FilesController < BaseController
      skip_before_action :refuse_large_body, only: :create
      before_action :set_subject
      before_action :set_attachment, only: %i[ show destroy ]

      def index
        attachments = @subject.files.attachments.includes(:blob).order(:id)
        render json: { data: attachments.map { |a| serialize_attachment(a) } }
      end

      def create
        uploads = extract_uploads
        if uploads.empty?
          raise Rapport::Records::ValidationError.new("Provide at least one file in `file` or `files[]`")
        end

        before_ids = @subject.files.attachments.pluck(:id)
        unless @subject.files.attach(uploads)
          raise Rapport::Records::ValidationError.new(@subject.errors.full_messages)
        end

        created = @subject.files.attachments.includes(:blob).where.not(id: before_ids).order(:id)
        render json: { data: created.map { |a| serialize_attachment(a) } }, status: :created
      end

      def show
        blob = @attachment.blob
        response.headers["Content-Security-Policy"] = "sandbox"
        send_data blob.download,
          filename: blob.filename.sanitized,
          disposition: "attachment",
          type: blob.content_type_for_serving
      end

      def destroy
        id = @attachment.id
        filename = @attachment.filename.to_s
        @attachment.purge
        render json: { deleted: true, id: id, filename: filename }
      end

      private
        def set_subject
          @subject = if params[:contact_id]
            Rapport::Records.find_record!("contact", params[:contact_id])
          elsif params[:company_id]
            Rapport::Records.find_record!("company", params[:company_id])
          elsif params[:deal_id]
            Rapport::Records.find_record!("deal", params[:deal_id])
          else
            raise Rapport::Records::NotFound.new("Record not found")
          end
        end

        def set_attachment
          @attachment = @subject.files.attachments.find(params[:id])
        end

        def extract_uploads
          candidates = []
          candidates << params[:file] if params[:file].present?
          candidates.concat(Array(params[:files])) if params[:files].present?
          candidates.select { |u| u.respond_to?(:original_filename) }
        end

        def serialize_attachment(attachment)
          blob = attachment.blob
          {
            id: attachment.id,
            subject_type: @subject.class.name,
            subject_id: @subject.id,
            filename: blob.filename.to_s,
            content_type: blob.content_type,
            byte_size: blob.byte_size,
            created_at: attachment.created_at.utc.iso8601
          }
        end
    end
  end
end
