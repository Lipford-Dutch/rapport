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

  # 0.4567 reads "46%"; nil reads as a dash. The CSV download writes the same.
  def report_percent(fraction)
    Rapport::Reports::Tables.percent(fraction)
  end

  # How long something took on average: "5 hours", "4.2 days"; nil reads as a dash.
  def report_duration(seconds)
    Rapport::Reports::Tables.duration(seconds)
  end

  # The share one count is of the largest, for bars that compare rows.
  def report_share(value, max)
    max.to_f.positive? ? value.to_f / max.to_f : 0.0
  end

  # This page with one thing changed; the pipeline, period and owner stay.
  def report_path_with(**changes)
    current = { **pipeline_param, range: (@range == Rapport::Reports::Summary::DEFAULT_RANGE ? nil : @range),
      owner: @owner_param.presence }
    reports_path(**current.merge(changes).compact)
  end

  def report_range_path(range)
    report_path_with(range: (range == Rapport::Reports::Summary::DEFAULT_RANGE ? nil : range))
  end

  def report_csv_path(table)
    report_path_with(format: :csv, table: table)
  end

  # The deals list behind a report row (Rapport::Reports::DrillDown).
  def report_deals_link(text, params, label:)
    link_to text, deals_path(params), class: "report-table__link", "aria-label": label
  end
end
