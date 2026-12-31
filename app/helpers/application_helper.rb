module ApplicationHelper
  MARK_PATH = Rails.root.join("app/assets/images/logo/rapport-mark.svg")

  # Chrome puts what a form held back into it on Back and on a refresh, also over
  # what somebody else has saved since, and whoever typed it: the next person signed
  # in would find it (test/system/signed_out_pages_test.rb). Not in our forms, unless
  # one asks for it, so the browser's history needs no mark of whose an entry is.
  # Rails drops autocomplete: here without a word; it belongs in html:.
  def form_with(autocomplete: "off", html: {}, **options, &)
    super(html: { autocomplete: autocomplete }.merge(html), **options, &)
  end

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

  # "Dec 8, 2026", or "Dec 8, 2026 · 2:29 AM" with the time, in the app's zone
  # (config.time_zone, from RAPPORT_TIME_ZONE). A dated time with the clock also
  # gets the local-time controller, which rewrites it in the browser's zone.
  # CLI and JSON output stay ISO 8601 UTC; this is for HTML only.
  def format_date(time, with_time: false)
    return tag.span("None", class: "muted") unless time

    zoned = time.in_time_zone
    label = with_time ? zoned.strftime("%b %-d, %Y · %-I:%M %p") : zoned.strftime("%b %-d, %Y")
    data = with_time ? { controller: "local-time" } : nil

    tag.time(label, datetime: zoned.iso8601, title: zoned.strftime("%b %-d, %Y at %-I:%M %p %Z"), class: "num", data: data)
  end

  def display_value(value)
    value.present? ? value : tag.span("None", class: "muted")
  end

  # A phone number that dials. "555-0100 ext. 12" dials the extension after it.
  def phone_link(phone)
    return tag.span("None", class: "muted") if phone.blank?

    number, extension = phone.to_s.split(/\s*(?:ext(?:ension)?\.?|x|#)\s*(?=\d+\s*\z)/i, 2)
    digits = number.to_s.gsub(/[^0-9+]/, "")
    return phone.to_s if digits.blank?

    uri = "tel:#{digits}"
    uri += ";ext=#{extension.strip}" if extension.present?
    link_to(phone, uri, class: "table__link num")
  end

  def external_link(url)
    return tag.span("None", class: "muted") if url.blank?

    uri = URI.parse(url.to_s)
    return tag.span(url) unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)

    link_to(external_link_label(url), uri.to_s, class: "table__link", target: "_blank", rel: "noopener noreferrer")
  rescue URI::InvalidURIError
    tag.span(url)
  end

  # "https://example.com/" reads as "example.com"; the href keeps the full URL.
  def external_link_label(url)
    url.to_s.strip.sub(%r{\Ahttps?://}i, "").sub(%r{/+\z}, "")
  end

  def sort_link(label, column, current_sort:, current_dir:, base_params: {})
    active = current_sort == column
    next_dir = (active && current_dir == "asc") ? "desc" : "asc"
    query = base_params.merge(sort: column, dir: next_dir, page: nil).compact
    # Every sortable header carries the arrow: quiet until hovered or focused, solid once sorted.
    link_to(query, class: "table__sort", "aria-current": (active ? "true" : nil)) do
      safe_join([ label, icon("arrow-up-down", size: :sm) ])
    end
  end

  def aria_sort_for(column, current_sort:, current_dir:)
    return nil unless current_sort == column

    current_dir == "desc" ? "descending" : "ascending"
  end
end
