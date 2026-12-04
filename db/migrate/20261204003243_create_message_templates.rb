class CreateMessageTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :message_templates do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :kind, null: false
      t.text :body, null: false
      t.string :pack_name

      t.timestamps
    end

    add_index :message_templates, :key, unique: true
  end
end
