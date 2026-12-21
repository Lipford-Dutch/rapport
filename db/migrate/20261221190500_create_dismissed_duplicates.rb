class CreateDismissedDuplicates < ActiveRecord::Migration[8.1]
  def change
    create_table :dismissed_duplicates do |t|
      t.string :record_type, null: false
      t.integer :first_id, null: false
      t.integer :second_id, null: false
      t.references :dismissed_by, foreign_key: { to_table: :users }, null: true
      t.timestamps
    end

    add_index :dismissed_duplicates, [ :record_type, :first_id, :second_id ],
      unique: true, name: "index_dismissed_duplicates_uniqueness"
  end
end
