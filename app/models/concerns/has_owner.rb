# An optional owning member on a contact or company. A deactivated member
# cannot be made owner (the rule deals and tasks follow); a record whose owner
# was deactivated later keeps them until someone changes it.
module HasOwner
  extend ActiveSupport::Concern

  included do
    belongs_to :owner, class_name: "User", optional: true

    validate :owner_must_exist, if: -> { owner_id.present? }
    validate :owner_must_be_active, if: -> { owner_id.present? && (new_record? || will_save_change_to_owner_id?) }
  end

  def owner_name
    owner&.name
  end

  private
    def owner_must_exist
      errors.add(:owner, :required) if owner.nil?
    end

    def owner_must_be_active
      return if owner.nil? || owner.active?

      errors.add(:owner, "is deactivated")
    end
end
