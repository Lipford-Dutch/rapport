module DuplicatesHelper
  # The form's data for the duplicate-check controller; only a new record is checked.
  def duplicate_check_data(record)
    return {} if record.persisted?

    { controller: "duplicate-check", duplicate_check_url_value: polymorphic_path([ :duplicates, record.class ]) }
  end

  # "a contact with this email", "a company with this name or website".
  def duplicate_phrase(record)
    record.is_a?(Contact) ? "a contact with this email" : "a company with this name or website"
  end

  # Each likely duplicate as a link that opens beside what is being typed.
  def duplicate_links(duplicates)
    safe_join(duplicates.map do |other|
      link_to("#{other.search_title}#{" (archived)" if other.archived?}", other, target: "_blank", rel: "noopener", data: { turbo_frame: "_top" })
    end, ", ")
  end
end
