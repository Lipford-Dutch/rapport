module RecordMergesHelper
  MOVE_WORDS = {
    deals: %w[deal deals], contacts: %w[contact contacts], activities: [ "timeline entry", "timeline entries" ],
    tasks: %w[task tasks], schedule_runs: [ "follow-up schedule", "follow-up schedules" ],
    files: [ "file or picture", "files or pictures" ]
  }.freeze

  # What the merge does to one field, in words, for the preview table.
  def merge_outcome_label(field, duplicate_label)
    case field.outcome
    when :fill then "Filled from #{duplicate_label}"
    when :note
      field.survivor_value.blank? ? "Goes into the notes (no longer valid for this field)" : "Kept; the other goes into the notes"
    else "Unchanged"
    end
  end

  # "2 deals", "1 timeline entry"... for each kind of record that moves.
  def merge_move_lines(counts)
    MOVE_WORDS.filter_map do |key, (one, many)|
      count = counts[key].to_i
      pluralize(count, one, plural: many) if count.positive?
    end
  end
end
