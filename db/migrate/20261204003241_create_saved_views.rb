class CreateSavedViews < ActiveRecord::Migration[8.1]
  def change
    create_table :saved_views do |t|
      t.string :record_type, null: false
      t.string :key, null: false
      t.string :name, null: false
      t.json :filters, default: [], null: false
      t.json :sort, default: {}, null: false
      t.json :columns, default: [], null: false
      t.integer :position, default: 0, null: false
      t.integer :version, default: 1, null: false
      t.string :pack_name

      t.timestamps
    end

    add_index :saved_views, [ :record_type, :key ], unique: true
    add_index :saved_views, [ :record_type, :position ]
  end
end
