# When a member last logged a call, note, meeting or message on a record.
# System entries (stage moves, wins) and field edits do not count.
class AddLastActivityAtToRecords < ActiveRecord::Migration[8.1]
  TABLES = { contacts: "Contact", companies: "Company", deals: "Deal" }.freeze

  def up
    TABLES.each_key do |table|
      add_column table, :last_activity_at, :datetime
      add_index table, :last_activity_at
    end

    TABLES.each do |table, subject_type|
      execute <<~SQL.squish
        UPDATE #{table} SET last_activity_at = (
          SELECT MAX(activities.occurred_at) FROM activities
          WHERE activities.subject_type = #{connection.quote(subject_type)}
            AND activities.subject_id = #{table}.id
            AND activities.system_entry = 0
        )
      SQL
    end
  end

  def down
    TABLES.each_key { |table| remove_column table, :last_activity_at }
  end
end
