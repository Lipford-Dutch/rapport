# A small picture on a record: a contact's photo or a company's logo.
# PNG, JPEG or WebP only, never SVG (an SVG can carry script), up to 5 MB.
# It is shown through an authenticated route as a 96px variant, twice the
# size of the largest avatar, so it stays sharp on high-density screens.
module HasPicture
  extend ActiveSupport::Concern

  CONTENT_TYPES = %w[image/png image/jpeg image/webp].freeze
  MAX_BYTES = 5.megabytes
  HINT = "PNG, JPG, or WebP up to 5 MB."

  class_methods do
    # has_picture :avatar, resize_to_fill: [ 96, 96 ]
    def has_picture(name, **transformations)
      has_one_attached name
      class_attribute :picture_name, instance_writer: false, default: name
      class_attribute :picture_transformations, instance_writer: false, default: transformations.freeze

      define_method(:"remove_#{name}") { @remove_picture || false }
      define_method(:"remove_#{name}=") { |value| @remove_picture = ActiveModel::Type::Boolean.new.cast(value) || false }

      before_validation :drop_removed_picture
      validate :picture_acceptable
    end
  end

  def picture
    public_send(picture_name)
  end

  # A picture that has been saved; a rejected upload still sitting on the
  # record does not count.
  def picture?
    picture.attached? && picture.blob.persisted?
  end

  def picture_variant
    picture.variant(picture_transformations)
  end

  private
    def new_picture?
      attachment_changes[picture_name.to_s].is_a?(ActiveStorage::Attached::Changes::CreateOne)
    end

    # A new upload wins over a ticked "Remove image" box.
    def drop_removed_picture
      return unless @remove_picture && !new_picture?

      public_send(:"#{picture_name}=", nil)
      @remove_picture = false
    end

    def picture_acceptable
      return unless new_picture?

      blob = picture.blob
      unless CONTENT_TYPES.include?(blob.content_type)
        errors.add(picture_name, "must be a PNG, JPG, or WebP image")
      end
      if blob.byte_size > MAX_BYTES
        errors.add(picture_name, "is too large (the most is 5 MB)")
      end
    end
end
