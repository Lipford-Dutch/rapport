class CreateStages < ActiveRecord::Migration[8.1]
  def change
    create_table :stages do |t|
      t.references :pipeline, null: false, foreign_key: true, index: false
      t.string :key, null: false
      t.string :name, null: false
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_index :stages, %i[pipeline_id key], unique: true
    add_index :stages, %i[pipeline_id position]
  end
end
