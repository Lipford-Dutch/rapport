module DealsHelper
  def money(amount)
    tag.span(number_to_currency(amount || 0), class: "num")
  end

  # The deal's state as plain text for an open stage, or an exception chip once won or lost.
  def deal_state(deal)
    case deal.status
    when "won" then tag.span(safe_join([ icon("trophy"), "Won" ]), class: "chip chip--won")
    when "lost" then tag.span(safe_join([ icon("circle-x"), "Lost" ]), class: "chip chip--lost")
    else tag.span(safe_join([ tag.span(class: "stage-label__dot"), deal.stage.name ]), class: "stage-label")
    end
  end

  def stage_step_class(stage, current, index, current_index)
    return nil if stage == current
    index < current_index ? "stage-track__step is-passed" : "stage-track__step"
  end
end
