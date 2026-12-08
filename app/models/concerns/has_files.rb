# Business documents kept on a record: quotes, signed agreements, photos of
# a job. Never credit applications, Social Security numbers or ID scans.
# Files are only ever served as downloads, so an HTML or SVG file cannot run
# in the app's origin.
module HasFiles
  extend ActiveSupport::Concern

  MAX_BYTES = 25.megabytes
  MAX_PER_UPLOAD = 20
  HINT = "Up to 25 MB each. Business documents only: never ID scans, Social Security numbers or credit applications."

  included do
    has_many_attached :files
    validate :new_files_acceptable
  end

  def sorted_files
    files.attachments.includes(:blob).sort_by { |a| [ -a.created_at.to_f, -a.id ] }
  end

  private
    def new_files_acceptable
      added = files.attachments.reject(&:persisted?).map(&:blob)
      return if added.empty?

      if added.size > MAX_PER_UPLOAD
        errors.add(:files, "are too many at once (the most is #{MAX_PER_UPLOAD})")
      end
      added.select { |blob| blob.byte_size > MAX_BYTES }.each do |blob|
        errors.add(:files, "#{blob.filename} is too large (the most is 25 MB)")
      end
      limit = ApplicationRecord::SHORT_TEXT_MAX
      if added.any? { |blob| blob.filename.to_s.length > limit }
        errors.add(:files, "need a name of at most #{limit} characters")
      end
    end
end
