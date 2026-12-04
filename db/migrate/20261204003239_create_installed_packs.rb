class CreateInstalledPacks < ActiveRecord::Migration[8.1]
  def change
    create_table :installed_packs do |t|
      t.string :name, null: false
      t.string :version, null: false
      t.text :description
      t.text :source_note
      t.datetime :installed_at, null: false

      t.timestamps
    end

    add_index :installed_packs, :name, unique: true
  end
end
