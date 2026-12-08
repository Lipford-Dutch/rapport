module ApplicationHelper
  MARK_PATH = Rails.root.join("app/assets/images/logo/rapport-mark.svg")

  def rapport_mark
    @rapport_mark ||= MARK_PATH.read.strip
      .sub("<svg ", '<svg aria-hidden="true" focusable="false" ')
      .html_safe # committed SVG asset, never user input
  end

  def avatar(name, kind: :person, size: nil)
    initials = name.to_s.strip.split(/\s+/).first(2).map { |w| w[0] }.join.upcase
    initials = "?" if initials.blank?
    classes = [ "avatar" ]
    classes << "avatar--#{kind}" unless kind == :person
    classes << "avatar--#{size}" if size
    tag.span(initials, class: classes.join(" "), "aria-hidden": "true")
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
