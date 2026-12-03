class CreateContacts < ActiveRecord::Migration[8.1]
  def change
    create_table :contacts do |t|
      t.string :first_name, null: false
      t.string :last_name
      t.string :email
      t.string :phone
      t.string :title
      t.text :notes
      t.references :company, null: true, foreign_key: { on_delete: :nullify }
      t.string :external_id
      t.datetime :archived_at

      t.timestamps
    end
    add_index :contacts, :external_id, unique: true, where: "external_id IS NOT NULL"
    add_index :contacts, :archived_at
    add_index :contacts, [ :last_name, :first_name ]
  end
end
