class AddExpectedCloseOnToDeals < ActiveRecord::Migration[8.1]
  # The general pack used to hold a deal's expected close as a date custom
  # field. Its values move to the new column, saved views that name it follow,
  # and the field goes. A custom field of another type under the same key is
  # somebody's own and is left alone; so is a value that is no date, whose
  # field is then retired rather than removed, so nothing is lost.
  KEY = "expected_close_on"
  CUSTOM = "custom.#{KEY}"

  class MigrationDeal < ActiveRecord::Base
    self.table_name = "deals"
  end

  class MigrationField < ActiveRecord::Base
    self.table_name = "custom_fields"
  end

  class MigrationView < ActiveRecord::Base
    self.table_name = "saved_views"
  end

  def up
    add_column :deals, :expected_close_on, :date
    add_index :deals, :expected_close_on
    MigrationDeal.reset_column_information

    field = MigrationField.find_by(record_type: "Deal", key: KEY)
    return if field && field.field_type != "date"

    leftover = false
    MigrationDeal.where("json_type(custom_values, ?) IS NOT NULL", "$.#{KEY}").find_each do |deal|
      values = deal.custom_values.dup
      raw = values[KEY].to_s.strip
      date = iso_date(raw)
      next leftover = true if date.nil? && raw.present?

      values.delete(KEY)
      deal.update_columns(expected_close_on: date, custom_values: values)
    end

    if leftover
      field&.update_columns(retired_at: field.retired_at || Time.current)
    else
      field&.delete
    end
    rename_in_views(CUSTOM, KEY)
  end

  def down
    field = MigrationField.find_by(record_type: "Deal", key: KEY)
    if field.nil? || field.field_type == "date"
      MigrationDeal.where.not(expected_close_on: nil).find_each do |deal|
        deal.update_columns(custom_values: deal.custom_values.merge(KEY => deal.expected_close_on.iso8601))
      end
      if field
        field.update_columns(retired_at: nil)
      else
        MigrationField.create!(record_type: "Deal", key: KEY, label: "Expected close", field_type: "date",
          options: [], group_name: "Forecast", position: MigrationField.where(record_type: "Deal").maximum(:position).to_i + 1)
      end
      rename_in_views(KEY, CUSTOM)
    end

    remove_index :deals, :expected_close_on
    remove_column :deals, :expected_close_on
    MigrationDeal.reset_column_information
  end

  private
    def iso_date(text)
      Date.iso8601(text) if text.match?(/\A\d{4}-\d{2}-\d{2}\z/)
    rescue Date::Error
      nil
    end

    # custom.x and custom:x are two spellings of one field.
    def rename_in_views(from, to)
      names = [ from, from.sub("custom.", "custom:") ]
      swap = ->(name) { names.include?(name) ? to : name }

      MigrationView.where(record_type: "Deal").find_each do |view|
        changes = {
          columns: Array(view.columns).map(&swap).uniq,
          filters: Array(view.filters).map { |f| f.is_a?(Hash) ? f.merge("field" => swap.(f["field"])) : f },
          sort: (view.sort.is_a?(Hash) && view.sort["field"] ? view.sort.merge("field" => swap.(view.sort["field"])) : view.sort),
          group_by: swap.(view.group_by)
        }
        changes.reject! { |name, value| view[name] == value }
        view.update_columns(changes) if changes.any?
      end
    end
end
