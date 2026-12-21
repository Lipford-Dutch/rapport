module SearchHelper
  GROUPS = [ %w[Contact Contacts], %w[Company Companies], %w[Deal Deals], %w[Activity Activities], %w[Task Tasks] ].freeze

  # Results grouped by record type in a fixed order: [[label, results], ...].
  def self.group_results(results, per_group: nil)
    by_type = results.group_by(&:record_type)
    GROUPS.filter_map do |type, label|
      list = by_type[type]
      next if list.blank?

      [ label, per_group ? list.first(per_group) : list ]
    end
  end

  def search_result_path(result)
    record = result.record
    return result.task_path if record.is_a?(Task)

    record.is_a?(Activity) ? polymorphic_path(record.subject, anchor: dom_id(record)) : polymorphic_path(record)
  end

  # The activity's kind and what it is about, for example "Call · Jordan Ellis".
  def search_result_title(result)
    record = result.record
    return result.title unless record.is_a?(Activity)

    [ result.title, subject_name(record.subject) ].compact.join(" · ")
  end

  def search_snippet(result)
    search_marked_text(result.snippet_parts)
  end

  def search_marked_text(parts)
    safe_join(parts.map { |text, hit| hit ? tag.mark(text) : text })
  end
end
