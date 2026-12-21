module DuplicatesHelper
  # The form's data for the duplicate-check controller; only a new record is checked.
  def duplicate_check_data(record)
    return {} if record.persisted?

    { controller: "duplicate-check", duplicate_check_url_value: polymorphic_path([ :duplicates, record.class ]) }
  end

  # "a contact with this email", "a contact with this phone", etc.
  def duplicate_phrase(record)
    if record.is_a?(Contact)
      has_email = Contact.email_key(record.email).present?
      has_phone = Contact.phone_key(record.phone).present?
      return "a contact with this email or phone" if has_email && has_phone
      return "a contact with this phone" if has_phone

      "a contact with this email"
    else
      has_phone = Company.phone_key(record.phone).present?
      has_name_or_site = Company.name_key(record.name).present? || Company.website_key(record.website).present?
      return "a company with this phone" if has_phone && !has_name_or_site
      return "a company with this name, website or phone" if has_phone

      "a company with this name or website"
    end
  end

  # Each likely duplicate as a link that opens beside what is being typed.
  def duplicate_links(duplicates)
    safe_join(duplicates.map do |other|
      link_to("#{other.search_title}#{" (archived)" if other.archived?}", other, target: "_blank", rel: "noopener", data: { turbo_frame: "_top" })
    end, ", ")
  end
end
