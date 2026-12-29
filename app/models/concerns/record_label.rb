module RecordLabel
  def label_for(record)
    record.is_a?(Contact) ? record.full_name : record.name
  end
end
