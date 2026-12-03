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
