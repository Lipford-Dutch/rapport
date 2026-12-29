module RecordSorting
  def sort_column(column)
    col = column.to_s
    return col if self::SORT_COLUMNS.include?(col)
    key = custom_sort_key(col)
    return "custom:#{key}" if key

    self::DEFAULT_SORT
  end

  def sort_direction(direction)
    value = direction.to_s.downcase
    value.in?(%w[asc desc]) ? value : self::DEFAULT_DIRECTION
  end
end
