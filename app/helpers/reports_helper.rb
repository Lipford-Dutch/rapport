module ReportsHelper
  # A horizontal bar for a share from 0 to 1, drawn in SVG so its length needs
  # no inline style. tone: brand, won or lost.
  def report_bar(fraction, tone: :brand)
    width = (fraction.to_f.clamp(0.0, 1.0) * 100).round(2)
    tag.svg(class: "report-bar report-bar--#{tone}", viewBox: "0 0 100 8", preserveAspectRatio: "none",
      focusable: "false", aria: { hidden: "true" }) do
      safe_join([
        tag.rect(class: "report-bar__track", width: 100, height: 8),
        (tag.rect(class: "report-bar__fill", width: width, height: 8) if width.positive?)
      ].compact)
    end
  end

  # 0.4567 reads "46%"; nil reads as a dash.
  def report_percent(fraction)
    return "—" if fraction.nil?

    number_to_percentage(fraction * 100, precision: 0)
  end

  # How long something took on average: "5 hours", "4.2 days"; nil reads as a dash.
  def report_duration(seconds)
    return "—" if seconds.nil?
    return "under an hour" if seconds < 1.hour
    return pluralize((seconds / 1.hour).floor, "hour") if seconds < 1.day

    days = (seconds / 1.day.to_f).round(1)
    days == days.to_i ? pluralize(days.to_i, "day") : "#{days} days"
  end

  # The share one count is of the largest, for bars that compare rows.
  def report_share(value, max)
    max.to_f.positive? ? value.to_f / max.to_f : 0.0
  end

  def report_range_path(range)
    reports_path(**pipeline_param, range: (range == Rapport::Reports::Summary::DEFAULT_RANGE ? nil : range))
  end
end
