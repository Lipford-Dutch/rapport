module DealsHelper
  def money(amount)
    tag.span(number_to_currency(amount || 0), class: "num")
  end

  # Every view writes amounts in the workspace currency (Settings > General),
  # including the views that call number_to_currency themselves. Options given
  # here (precision: 0) still apply.
  def number_to_currency(number, options = {})
    super(number, Rapport::Money.options(precision: options[:precision]).merge(options.except(:precision)))
  end

  # The deal's state as plain text (no dot) for an open stage, or an exception chip once won or lost.
  def deal_state(deal)
    case deal.status
    when "won" then tag.span(safe_join([ icon("trophy"), "Won" ]), class: "chip chip--won")
    when "lost" then tag.span(safe_join([ icon("circle-x"), "Lost" ]), class: "chip chip--lost")
    else tag.span(deal.stage.name, class: "stage-label", title: deal.stage.name)
    end
  end

  # "Idle · 12d" once an open deal has gone longer than its stage's rotting_days
  # without a member-written activity; "Rotting · 30d" at twice that or more.
  # Nothing for a deal that is not rotting.
  def deal_rot_badge(deal, today: Date.current)
    return unless deal.rotting?(today)

    days = deal.days_since_activity(today)
    bad = deal.badly_rotting?(today)
    tag.span(safe_join([ icon("calendar-clock", size: :sm), "#{bad ? "Rotting" : "Idle"} · #{days}d" ]),
      class: "chip chip--rot #{bad ? "chip--overdue" : "chip--attention"}",
      title: "No activity for #{pluralize(days, "day")}; #{deal.stage.name} allows #{pluralize(deal.stage.rotting_days, "day")}",
      data: { rot: bad ? "rotting" : "idle" })
  end

  # Whether a deals page shows the pipeline select: more than one pipeline, or an archived one open.
  def pipeline_select?(pipelines, current)
    pipelines.size > 1 || current.archived?
  end
end
