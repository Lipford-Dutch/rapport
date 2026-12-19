class AddViewSharingAndIndexTasks < ActiveRecord::Migration[8.1]
  def up
    add_column :saved_views, :shared, :boolean, null: false, default: false
    execute "UPDATE saved_views SET shared = TRUE"

    # Leave an empty cache empty so ensure_built! rebuilds all record types.
    execute <<~SQL
      INSERT INTO search_entries(rowid, record_type, record_id, title, body, keys)
      SELECT id * 8 + 5, 'Task', id, title, '', '' FROM tasks
      WHERE EXISTS (SELECT 1 FROM search_entries)
    SQL
  end

  def down
    execute "DELETE FROM search_entries WHERE record_type = 'Task'"
    remove_column :saved_views, :shared
  end
end
