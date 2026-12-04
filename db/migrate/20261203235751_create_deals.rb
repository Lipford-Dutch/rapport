class CreateDeals < ActiveRecord::Migration[8.1]
  def change
    create_table :deals do |t|
      t.string :name, null: false
      t.references :contact, null: false, foreign_key: true
      t.references :company, foreign_key: { on_delete: :nullify }
      t.decimal :value, precision: 14, scale: 2, null: false, default: 0
      t.references :owner, null: false, foreign_key: { to_table: :users }
      t.references :pipeline, null: false, foreign_key: true
      t.references :stage, null: false, foreign_key: true
      t.string :status, null: false, default: "open"
      t.datetime :closed_at
      t.text :lost_reason
      t.string :external_id
      t.datetime :archived_at

      t.timestamps
    end
    add_index :deals, %i[status archived_at]
    add_index :deals, :external_id, unique: true, where: "external_id IS NOT NULL"
  end
end
