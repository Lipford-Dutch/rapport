# Remembers a pair of contacts or companies a member marked "Not duplicates"
# so the duplicates page stops suggesting them. IDs are stored in ascending
# order so (a, b) and (b, a) are always the same row.
class DismissedDuplicate < ApplicationRecord
  RECORD_TYPES = %w[Contact Company].freeze

  belongs_to :dismissed_by, class_name: "User", optional: true

  before_validation :canonicalize_pair

  validates :record_type, inclusion: { in: RECORD_TYPES }
  validates :first_id, :second_id, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validate :distinct_records

  def self.dismiss!(record_type:, first_id:, second_id:, by: nil)
    a, b = [ first_id.to_i, second_id.to_i ].minmax
    find_or_create_by!(record_type: record_type.to_s, first_id: a, second_id: b) do |row|
      row.dismissed_by = by
    end
  rescue ActiveRecord::RecordNotUnique
    find_by!(record_type: record_type.to_s, first_id: a, second_id: b)
  end

  def self.dismissed_pairs_for(record_type)
    where(record_type: record_type.to_s).pluck(:first_id, :second_id).to_set
  end

  private
    def canonicalize_pair
      return unless first_id.present? && second_id.present?

      self.first_id, self.second_id = [ first_id.to_i, second_id.to_i ].minmax
    end

    def distinct_records
      errors.add(:second_id, "must be a different record") if first_id.present? && first_id == second_id
    end
end
