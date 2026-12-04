class CreateActivities < ActiveRecord::Migration[8.1]
  def change
    create_table :activities do |t|
      t.references :subject, polymorphic: true, null: false, index: false
      t.string :kind, null: false
      t.text :body, null: false
      t.datetime :occurred_at, null: false
      t.references :user, foreign_key: true
      t.string :agent_name
      t.boolean :system_entry, null: false, default: false

      t.timestamps
    end
    add_index :activities, %i[subject_type subject_id occurred_at]
  end
end
