# Cells of the record lists: one line each, long values cut short with an
# ellipsis and the full value in a title, and an empty value left blank
# (detail pages keep "None" beside a label).
module ListCellsHelper
  # Content cut to its cell, with an ellipsis and the full text on hover, only
  # when the columns do not fit. A hidden copy of the text sets how narrow the
  # column may get: a few characters; for a short cell (a phone, an owner) its
  # text up to 7rem; for a wide one (an email) up to 17rem; for a record name
  # (cell_floor name: true) 16rem, 19rem with no avatar. Other columns give way first.
  def cell_clip(content, title:, size: nil)
    tag.span(class: [ "table__clip", ("table__clip--#{size}" if size) ], title: title) do
      tag.span(tag.span(content), class: "table__clip-text") + cell_floor(title)
    end
  end

  # The hidden copy that keeps a column from shrinking below it (see cell_clip),
  # drawn from an attribute so it is no part of the cell's text.
  def cell_floor(text, name: false)
    tag.span(class: [ "table__clip-floor", ("table__clip-floor--name" if name) ], data: { floor: text }, aria: { hidden: true })
  end

  # size: :short or :wide (see cell_clip).
  def cell_text(value, size: nil)
    cell_clip(value, title: value, size: size) if value.present?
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
    cell_clip(phone, title: phone, size: :short) if phone.present?
  end
end
