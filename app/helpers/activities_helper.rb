module ActivitiesHelper
  KIND_ICONS = { "note" => "notebook-pen", "call" => "phone", "meeting" => "calendar", "message" => "message-square" }.freeze

  def activity_icon(activity)
    activity.system_entry ? "history" : KIND_ICONS.fetch(activity.kind, "notebook-pen")
  end

  def activity_kind_label(kind)
    kind.capitalize
  end
end
