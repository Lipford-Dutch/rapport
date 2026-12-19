module RecordErasesHelper
  UNLINK_WORDS = {
    contacts: %w[contact contacts],
    deals: %w[deal deals]
  }.freeze

  DELETE_WORDS = {
    activities: [ "timeline entry", "timeline entries" ],
    tasks: %w[task tasks],
    schedule_runs: [ "follow-up schedule", "follow-up schedules" ],
    taggings: %w[tag tags],
    linked_records: [ "connected-app link", "connected-app links" ],
    files: [ "file or picture", "files or pictures" ]
  }.freeze

  def erase_unlink_lines(counts)
    UNLINK_WORDS.filter_map do |key, (one, many)|
      count = counts[key].to_i
      pluralize(count, one, plural: many) if count.positive?
    end
  end

  def erase_delete_lines(counts)
    DELETE_WORDS.filter_map do |key, (one, many)|
      count = counts[key].to_i
      pluralize(count, one, plural: many) if count.positive?
    end
  end
end
