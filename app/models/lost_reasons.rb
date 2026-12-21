# The reasons deals in one pipeline were lost for, offered when marking
# another deal lost: most used first, and reasons that differ only in case or
# surrounding spaces counted as one (as the reports group them), each written
# the way it is written most often.
class LostReasons
  LIMIT = 20

  def self.for(pipeline, limit: LIMIT)
    reasons = Deal.where(pipeline: pipeline, status: "lost").where.not(lost_reason: nil).pluck(:lost_reason)
    reasons.map(&:strip).reject(&:empty?)
      .group_by(&:downcase)
      .map { |_key, spellings| [ spellings.tally.max_by { |text, count| [ count, text ] }.first, spellings.size ] }
      .sort_by { |text, count| [ -count, text.downcase ] }
      .first(limit)
      .map(&:first)
  end
end
