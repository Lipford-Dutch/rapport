# Small install-wide values kept in the database (the business name, the
# currency, the event feed's epoch): one row per key.
class CreateWorkspaceSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :workspace_settings do |t|
      t.string :key, null: false
      t.text :value
      t.timestamps
    end
    add_index :workspace_settings, :key, unique: true
  end
end
