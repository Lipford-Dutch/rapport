module CustomFieldsHelper
  # What a long text value may carry on its elements: Rails' safe list without
  # class, since Rapport writes no classes into stored text.
  LONG_TEXT_ATTRIBUTES = (ActionView::Base.sanitized_allowed_attributes.to_a - %w[class]).freeze

  def format_calendar_date(date)
    return tag.span("None", class: "muted") unless date

    parsed = date.is_a?(Date) ? date : Date.iso8601(date.to_s)
    tag.time(parsed.strftime("%b %-d, %Y"), datetime: parsed.iso8601, title: parsed.iso8601, class: "num")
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
    when "currency"
      value.is_a?(Numeric) ? tag.span(number_to_currency(value), class: "num") : value.to_s
    when "textarea"
      simple_format(value.to_s, { class: "custom-value__text" }, wrapper_tag: "span",
        sanitize_options: { attributes: LONG_TEXT_ATTRIBUTES })
    when "url"
      external_link(value.to_s)
    when "email"
      email = value.to_s
      URI::MailTo::EMAIL_REGEXP.match?(email) ? mail_to(email, email, class: "table__link") : email
    when "phone"
      phone_link(value.to_s)
    when "checkbox"
      format_checkbox_value(value)
    when "multi_select"
      format_choices(field, Array(value))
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

  # A field with nothing in it: unset, blank, or a multi-select with no choice.
  def empty_custom_value?(record, field)
    raw = record.raw_custom_value(field.key)
    raw.nil? || (raw.respond_to?(:empty?) && raw.empty?) || raw.to_s.strip.empty?
  end

  def format_checkbox_value(value)
    case value
    when true then tag.span(safe_join([ icon("check", size: :sm), "Yes" ]), class: "checkbox-value checkbox-value--yes")
    when false then tag.span("No", class: "checkbox-value")
    else value.to_s
    end
  end

  # Chosen options as chips; one no longer offered says so.
  def format_choices(field, values)
    return tag.span("None", class: "muted") if values.empty?

    tag.span(class: "choices") do
      safe_join(values.map do |value|
        stale = !Array(field.options).include?(value)
        tag.span(stale ? "#{value} (no longer an option)" : value, class: "choice#{' choice--stale' if stale}")
      end)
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
    when "currency"
      number_field_tag(input_name, raw, id: input_id, step: "0.01", required: html_required, autofocus: autofocus, class: "input num", inputmode: "decimal")
    when "textarea"
      text_area_tag(input_name, raw, id: input_id, rows: 3, required: html_required, autofocus: autofocus, class: "input")
    when "url"
      url_field_tag(input_name, raw, id: input_id, required: html_required, autofocus: autofocus, class: "input", placeholder: "https://example.com")
    when "email"
      email_field_tag(input_name, raw, id: input_id, required: html_required, autofocus: autofocus, class: "input")
    when "phone"
      telephone_field_tag(input_name, raw, id: input_id, required: html_required, autofocus: autofocus, class: "input")
    when "checkbox"
      checked = record.custom_value(field.key, field: field) == true
      tag.span(class: "choice-input") do
        safe_join([
          hidden_field_tag(input_name, "false", id: nil),
          tag.label(class: "columns-form__option") do
            safe_join([ check_box_tag(input_name, "true", checked, id: input_id, autofocus: autofocus), tag.span("Yes") ])
          end
        ])
      end
    when "multi_select"
      multi_select_input(record, field, input_name, input_id, autofocus: autofocus)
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

  # One checkbox per option, plus any chosen value no longer offered so that
  # saving the form keeps it. The hidden blank lets every box be unticked.
  def multi_select_input(record, field, input_name, input_id, autofocus: false)
    chosen = Array(record.raw_custom_value(field.key)).map(&:to_s)
    options = Array(field.options) | chosen
    name = "#{input_name}[]"
    tag.fieldset(class: "choice-input choice-input--multi", id: input_id, aria: { labelledby: "#{input_id}_label" }) do
      safe_join([
        hidden_field_tag(name, "", id: nil),
        *options.each_with_index.map do |option, index|
          stale = !Array(field.options).include?(option)
          tag.label(class: "columns-form__option") do
            safe_join([
              check_box_tag(name, option, chosen.include?(option), id: "#{input_id}_#{index}", autofocus: autofocus && index.zero?),
              tag.span(stale ? "#{option} (no longer an option)" : option)
            ])
          end
        end
      ])
    end
  end

  # The label above a custom field's input; a multi-select's names its group of boxes.
  def custom_field_label(record, field, text = field.label, prefix: nil, **options)
    input_id = "#{prefix || record.model_name.param_key}_custom_fields_#{field.key}"
    if field.multi_select?
      tag.span(text, id: "#{input_id}_label", class: [ "field__label", options[:class] ].compact.join(" "))
    else
      label_tag(input_id, text, **options)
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
