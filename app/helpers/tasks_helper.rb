module TasksHelper
  # "Overdue · 2d" or "Today" as an exception chip; nothing for a later or done task.
  def task_due_chip(task, today)
    date_title = task.due_on.strftime("%b %-d, %Y")
    if task.overdue?(today)
      tag.span("Overdue · #{task.days_overdue(today)}d", class: "chip chip--overdue", title: date_title)
    elsif task.due_today?(today)
      tag.span("Today", class: "chip chip--attention", title: date_title)
    end
  end

  def task_due_date(date)
    tag.time(date.strftime("%b %-d, %Y"), datetime: date.iso8601, title: date.iso8601, class: "num")
  end

  def task_due_time(task)
    return nil if task.due_time.blank?

    hour, minute = task.due_time.split(":").map(&:to_i)
    period = hour >= 12 ? "PM" : "AM"
    hour12 = hour % 12
    hour12 = 12 if hour12.zero?
    tag.span(format("%d:%02d %s", hour12, minute, period), class: "task__time num")
  end

  def coming_up_day_heading(day, today)
    if day == today + 1
      "Tomorrow · #{day.strftime('%a, %b %-d, %Y')}"
    else
      day.strftime("%a, %b %-d, %Y")
    end
  end

  def task_groups(tasks, today)
    week_end = today + Today::COMING_UP_DAYS
    groups = {
      "Overdue" => [],
      "Today" => [],
      "This week" => [],
      "Later" => []
    }
    tasks.each do |task|
      if task.due_on < today
        groups["Overdue"] << task
      elsif task.due_on == today
        groups["Today"] << task
      elsif task.due_on <= week_end
        groups["This week"] << task
      else
        groups["Later"] << task
      end
    end
    groups.select { |_, list| list.any? }
  end

  def task_subject_value(task)
    task.subject ? "#{task.subject_type}:#{task.subject_id}" : nil
  end

  def format_task_day(date)
    date.strftime("%a, %b %-d")
  end

  # Grouped choices for a task's "About" picker, with values like "Contact:201".
  def task_subject_options(task)
    groups = {
      "Contacts" => Contact.active.sorted_by("name", "asc").map { |c| [ c.full_name, "Contact:#{c.id}" ] },
      "Companies" => Company.active.order(:name, :id).map { |c| [ c.name, "Company:#{c.id}" ] },
      "Deals" => Deal.active.order(:name, :id).map { |d| [ d.name, "Deal:#{d.id}" ] }
    }
    if task.subject && groups.values.flatten(1).none? { |(_, value)| value == "#{task.subject_type}:#{task.subject_id}" }
      groups[task.subject_type.pluralize] << [ subject_name(task.subject), "#{task.subject_type}:#{task.subject_id}" ]
    end
    grouped_options_for_select(groups, task.subject ? "#{task.subject_type}:#{task.subject_id}" : nil)
  end

  def subject_name(subject)
    case subject
    when Contact then subject.full_name
    when Company, Deal then subject.name
    end
  end

  # The active message template a scheduled task's step names, looked up once
  # per request however many tasks are drawn.
  def task_message_template(task)
    return nil if task.template_key.blank?

    @task_message_templates ||= MessageTemplate.active.index_by(&:key)
    @task_message_templates[task.template_key]
  end

  # Where a task's template badge goes: the template filled in for the task's
  # record, or the template itself when the task is about nothing.
  def task_template_path(task, template)
    if task.subject
      polymorphic_path([ task.subject, :message_template ], id: template.id)
    else
      edit_template_path(template)
    end
  end
end
