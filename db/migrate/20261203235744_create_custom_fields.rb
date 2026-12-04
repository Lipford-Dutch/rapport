class CreateCustomFields < ActiveRecord::Migration[8.1]
  def change
    create_table :custom_fields do |t|
      t.string :record_type, null: false
      t.string :key, null: false
      t.string :label, null: false
      t.string :field_type, null: false
      t.json :options, null: false, default: []
      t.boolean :required, null: false, default: false
      t.integer :position, null: false, default: 0
      t.string :group_name
      t.datetime :retired_at

      t.timestamps
    end

    add_index :custom_fields, %i[ record_type key ], unique: true
    add_index :custom_fields, %i[ record_type retired_at position ]
  end
end
