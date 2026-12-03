class CreateCompanies < ActiveRecord::Migration[8.1]
  def change
    create_table :companies do |t|
      t.string :name, null: false
      t.string :website
      t.string :phone
      t.text :address
      t.text :notes
      t.string :external_id
      t.datetime :archived_at

      t.timestamps
    end
    add_index :companies, :external_id, unique: true, where: "external_id IS NOT NULL"
    add_index :companies, :archived_at
    add_index :companies, :name
  end
end
