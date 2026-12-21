# Maps a merged contact's or company's old ID to its surviving record so old
# bookmarks, event URLs, and API/CLI/MCP lookups know where the record went.
class MergedRecord < ApplicationRecord
  MODELS = { "Contact" => Contact, "Company" => Company }.freeze

  validates :record_type, inclusion: { in: MODELS.keys }
  validates :merged_id, presence: true, uniqueness: { scope: :record_type }
  validates :survivor_id, presence: true

  # Returns the surviving record for a merged ID, or nil if no live survivor exists.
  def self.survivor_for(record_type, merged_id)
    model = MODELS[record_type.to_s]
    return nil unless model

    mapping = find_by(record_type: model.name, merged_id: merged_id)
    return nil unless mapping

    model.find_by(id: mapping.survivor_id)
  end

  # Records duplicate -> survivor and flattens any earlier merges into duplicate
  # so every lookup resolves in one hop.
  def self.record_merge!(record_type:, merged_id:, survivor_id:)
    type = record_type.to_s
    where(record_type: type, survivor_id: merged_id).update_all(survivor_id: survivor_id)
    create!(record_type: type, merged_id: merged_id, survivor_id: survivor_id)
  end

  # Removes all map rows pointing to or from an erased record.
  def self.erase_for!(record_type:, record_id:)
    type = record_type.to_s
    where(record_type: type, survivor_id: record_id)
      .or(where(record_type: type, merged_id: record_id))
      .delete_all
  end
end
