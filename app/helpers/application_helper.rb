module ApplicationHelper
  MARK_PATH = Rails.root.join("app/assets/images/logo/rapport-mark.svg")

  def rapport_mark
    @rapport_mark ||= MARK_PATH.read.strip
      .sub("<svg ", '<svg aria-hidden="true" focusable="false" ')
      .html_safe # committed SVG asset, never user input
  end

  # A person's or company's avatar: the uploaded photo or logo when there is
  # one, otherwise up to two initials. Takes a Contact, a Company or a name.
  def avatar(subject, kind: nil, size: nil)
    kind ||= subject.is_a?(Company) ? :company : :person
    classes = [ "avatar" ]
    classes << "avatar--#{kind}" unless kind == :person
    classes << "avatar--#{size}" if size

    if subject.respond_to?(:picture?) && subject.picture?
      classes << "avatar--image"
      return tag.span(class: classes.join(" "), "aria-hidden": "true") do
        image_tag(picture_path(subject), alt: "", loading: "lazy", decoding: "async", class: "avatar__image")
      end
    end

    tag.span(monogram(avatar_name(subject)), class: classes.join(" "), "aria-hidden": "true")
  end

  # Up to two initials from the words of a name, skipping punctuation:
  # "Alder & Pine Studio" is AP, not A&.
  def monogram(name)
    initials = name.to_s.scan(/[[:alnum:]]+/).first(2).map { |word| word[0] }.join.upcase
    initials.presence || "?"
  end

  def avatar_name(subject)
    case subject
    when Contact then subject.full_name
    when Company then subject.name
    else subject.to_s
    end
  end

  # The signed-in route that serves a record's photo or logo; the blob id in
  # the query lets the browser cache it until it is replaced.
  def picture_path(record)
    polymorphic_path([ record, record.picture_name ], v: record.picture.blob_id)
  end

  # The signed-in route that downloads one of a record's files.
  def record_file_path(record, attachment)
    polymorphic_path([ record, :file ], id: attachment.id)
  end

  def format_date(time, with_time: false)
    return tag.span("None", class: "muted") unless time

    utc = time.utc
    iso = utc.strftime("%Y-%m-%d %H:%M")
    label =
      if with_time
        utc.year == Time.current.utc.year ? utc.strftime("%b %-d, %H:%M") : utc.strftime("%b %-d, %Y, %H:%M")
      elsif utc.year == Time.current.utc.year
        utc.strftime("%b %-d")
      else
        utc.strftime("%b %-d, %Y")
      end

    tag.time(label, datetime: utc.iso8601, title: iso, class: "num")
  end

  def display_value(value)
    value.present? ? value : tag.span("None", class: "muted")
  end

  def external_link(url)
    return tag.span("None", class: "muted") if url.blank?

    uri = URI.parse(url.to_s)
    return tag.span(url) unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)

    link_to(url, uri.to_s, target: "_blank", rel: "noopener noreferrer")
  rescue URI::InvalidURIError
    tag.span(url)
  end

  def sort_link(label, column, current_sort:, current_dir:, base_params: {})
    active = current_sort == column
    next_dir = (active && current_dir == "asc") ? "desc" : "asc"
    query = base_params.merge(sort: column, dir: next_dir, page: nil).compact
    link_to(query, class: "table__sort", "aria-current": (active ? "true" : nil)) do
      safe_join([
        label,
        (icon("arrow-up-down", size: :sm) if active)
      ].compact)
    end
  end

  def aria_sort_for(column, current_sort:, current_dir:)
    return nil unless current_sort == column

    current_dir == "desc" ? "descending" : "ascending"
  end
end
