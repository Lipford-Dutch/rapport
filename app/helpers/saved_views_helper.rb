module SavedViewsHelper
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

  def filter_phrase_for(record_type, filter)
    Rapport::Views::Query.filter_phrase(record_type, filter)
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
