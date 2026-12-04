module TasksHelper
  # "Overdue · 2d" or "Today" as an exception chip; nothing for a later or done task.
  def task_due_chip(task, today)
    if task.overdue?(today)
      tag.span("Overdue · #{task.days_overdue(today)}d", class: "chip chip--overdue")
    elsif task.due_today?(today)
      tag.span("Today", class: "chip chip--attention")
    end
  end

  def task_due_date(date)
    label = date.year == Date.current.year ? date.strftime("%b %-d") : date.strftime("%b %-d, %Y")
    tag.time(label, datetime: date.iso8601, title: date.iso8601, class: "num")
  end

  def subject_name(subject)
    case subject
    when Contact then subject.full_name
    when Company, Deal then subject.name
    end
  end
end
