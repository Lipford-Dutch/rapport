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

  # The share one count is of the largest, for bars that compare rows.
  def report_share(value, max)
    max.to_f.positive? ? value.to_f / max.to_f : 0.0
  end

  def report_range_path(range)
    reports_path(**pipeline_param, range: (range == Rapport::Reports::Summary::DEFAULT_RANGE ? nil : range))
  end
end
