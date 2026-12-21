# Cells of the record lists: one line each, long values cut short with an
# ellipsis and the full value in a title, and an empty value left blank
# (detail pages keep "None" beside a label).
module ListCellsHelper
  # Content clipped to its cell, with the full text on hover.
  def cell_clip(content, title:)
    tag.span(content, class: "table__clip", title: title)
  end

  def cell_text(value)
    cell_clip(value, title: value) if value.present?
  end

  # A record link in a cell, such as a deal's contact or a contact's company.
  def cell_link(label, record)
    cell_clip(link_to(label, record, class: "table__link"), title: label) if record && label.present?
  end

  def cell_date(time)
    format_date(time) if time
  end

  def cell_calendar_date(date)
    format_calendar_date(date) if date
  end

  def cell_tags(tags, path_helper:)
    names = tags.map(&:name).sort
    cell_clip(render_tags(tags, path_helper: path_helper), title: names.map { |name| "##{name}" }.join(" ")) if names.any?
  end

  def cell_custom(record, field)
    value = record.custom_value(field.key, field: field)
    return if value.nil? || value == "" || value == []

    shown = format_custom_value(record, field)
    cell_clip(shown, title: strip_tags(shown.to_s).squish)
  end

  def cell_website(url)
    external_link(url) if url.present?
  end

  def cell_phone(phone)
    cell_clip(phone, title: phone) if phone.present?
  end
end
