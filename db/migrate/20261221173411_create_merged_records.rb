class CreateMergedRecords < ActiveRecord::Migration[8.0]
  def change
    create_table :merged_records do |t|
      t.string :record_type, null: false
      t.integer :merged_id, null: false
      t.integer :survivor_id, null: false

      t.timestamps
    end

    add_index :merged_records, [ :record_type, :merged_id ], unique: true
    add_index :merged_records, [ :record_type, :survivor_id ]
  end
end
