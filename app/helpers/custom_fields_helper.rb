module CustomFieldsHelper
  def format_calendar_date(date)
    return tag.span("None", class: "muted") unless date

    parsed = date.is_a?(Date) ? date : Date.iso8601(date.to_s)
    label = parsed.year == Time.current.utc.year ? parsed.strftime("%b %-d") : parsed.strftime("%b %-d, %Y")
    tag.time(label, datetime: parsed.iso8601, title: parsed.iso8601, class: "num")
  rescue Date::Error
    date.to_s
  end

  def format_custom_value(record, field)
    value = record.custom_value(field.key, field: field)
    return tag.span("None", class: "muted") if value.nil? || value == ""

    case field.field_type
    when "date"
      format_calendar_date(value)
    when "number"
      tag.span(value.to_s, class: "num")
    when "select"
      if Array(field.options).include?(value.to_s)
        value.to_s
      else
        safe_join([ value.to_s, " ", tag.span("(no longer an option)", class: "muted") ])
      end
    else
      value.to_s
    end
  end

  def custom_field_input(record, field, prefix: nil, autofocus: false)
    param_prefix = prefix || record.model_name.param_key
    input_name = "#{param_prefix}[custom_fields][#{field.key}]"
    input_id = "#{param_prefix}_custom_fields_#{field.key}"
    raw = record.raw_custom_value(field.key)
    html_required = field.required? && (record.new_record? || raw.present?)

    case field.field_type
    when "number"
      number_field_tag(input_name, raw, id: input_id, step: "any", required: html_required, autofocus: autofocus, class: "input num")
    when "date"
      date_field_tag(input_name, raw, id: input_id, required: html_required, autofocus: autofocus, class: "input num")
    when "select"
      blank_label = html_required ? "Select..." : "None"
      choices = Array(field.options).map { |opt| [ opt, opt ] }
      if raw.present? && !Array(field.options).include?(raw.to_s)
        choices.unshift([ "#{raw} (no longer an option)", raw.to_s ])
      end
      select_tag(
        input_name,
        options_for_select(choices, raw.to_s),
        id: input_id,
        include_blank: blank_label,
        required: html_required,
        autofocus: autofocus,
        class: "input"
      )
    else
      text_field_tag(input_name, raw, id: input_id, required: html_required, autofocus: autofocus, class: "input")
    end
  end

  def inline_field_frame_id(record, field_key)
    dom_id(record, "inline_#{field_key}")
  end

  def custom_field_error(record, field)
    record.errors[:"custom_#{field.key}"].first
  end

  def render_tags(tags, path_helper: nil)
    names = tags.map(&:name).sort
    return tag.span("None", class: "muted") if names.empty?

    tag.div(class: "tags") do
      safe_join(names.map do |name|
        if path_helper
          link_to("##{name}", path_helper.call(name), class: "tag tag--link", data: { turbo_frame: "_top" })
        else
          tag.span("##{name}", class: "tag")
        end
      end)
    end
  end
end
