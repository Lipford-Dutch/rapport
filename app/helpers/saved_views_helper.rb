module SavedViewsHelper
  def delete_view_confirmation(view)
    undo = view.from_pack? ? pack_view_loss(view) : "This cannot be undone."
    "Delete the view #{view.name}#{" for everyone" if view.shared?}? No records are deleted. #{undo}"
  end

  # The installer skips a version already installed, so a deleted view returns,
  # as the pack defines it, only with a newer one or `pack install --force`.
  def pack_view_loss(view)
    "Changes made to it are lost, and in the app, reinstalling the same version of the #{view.pack_name} pack does not bring it back."
  end

  ListSection = Data.define(:group, :records)

  # The rows of a list in sections: one per group for a grouped view, else one.
  def list_sections(records)
    if @groups
      @groups.map { |group| ListSection.new(group: group, records: group.records) }
    else
      [ ListSection.new(group: nil, records: records) ]
    end
  end

  # A group's value as shown in its header row; "None" for an empty value.
  def group_label(grouping, group)
    return tag.span("None", class: "muted") if group.key.nil?

    record = group.records.first
    if (assoc = grouping.association)
      record.public_send(assoc)&.name || tag.span("None", class: "muted")
    elsif (field = grouping.custom_field)
      format_custom_value(record, field)
    elsif grouping.field == "status"
      group.key.to_s.capitalize
    elsif group.key.is_a?(Date)
      format_calendar_date(group.key)
    else
      group.key.to_s
    end
  end
  def encode_filter(filter)
    if SavedView::VALUELESS_OPS.include?(filter["op"])
      "#{filter['field']}|#{filter['op']}"
    else
      "#{filter['field']}|#{filter['op']}|#{filter['value']}"
    end
  end

  def encoded_filters(filters)
    Array(filters).map { |f| encode_filter(f) }.presence
  end

  def filter_phrase_for(record_type, filter, pipeline: nil)
    Rapport::Views::Query.filter_phrase(record_type, filter, pipeline: pipeline)
  end

  def filter_row_error(saved_view, filter)
    return nil unless saved_view.errors[:filters].any?
    return nil if filter["field"].blank?

    Rapport::Views::FilterValues.validate(saved_view.record_type, filter["field"], filter["op"], filter["value"])
  end

  def list_column_sort_key(record_type, col)
    if (key = Rapport::Views::Query.extract_custom_key(col))
      "custom:#{key}"
    elsif Array(Rapport::Views::Query::CORE_SORT_FIELDS[record_type.to_s]).include?(col)
      col
    end
  end

  def list_column_label(record_type, col, custom_fields_by_key: nil)
    if (key = Rapport::Views::Query.extract_custom_key(col))
      custom_fields_by_key&.dig(key)&.label || Rapport::Views::Columns.label_for(record_type, col)
    else
      Rapport::Views::Columns.label_for(record_type, col)
    end
  end

  def params_without_filter(base_params, filters, index)
    remaining = filters.each_with_index.reject { |_, i| i == index }.map(&:first)
    encoded = encoded_filters(remaining)
    if encoded
      base_params.merge(f: encoded, f_override: "1")
    else
      base_params.except(:f).merge(f_override: "1")
    end
  end

  def saved_view_list_path(view)
    case view.record_type
    when "Contact" then contacts_path(saved_view: view.key)
    when "Company" then companies_path(saved_view: view.key)
    when "Deal" then deals_path(saved_view: view.key)
    else root_path
    end
  end

  def sort_options_for(record_type)
    core = Array(Rapport::Views::Query::CORE_SORT_FIELDS[record_type.to_s]).map { |c| [ c.humanize, c ] }
    custom = CustomField.active_for(record_type).map { |f| [ f.label, "custom.#{f.key}" ] }
    core + custom
  end

  def filter_op_options
    SavedView::OPS.map { |op| [ Rapport::Views::Query::OP_LABELS[op] || op, op ] }
  end
end
