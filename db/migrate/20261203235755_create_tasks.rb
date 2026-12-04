class CreateTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :tasks do |t|
      t.string :title, null: false
      t.date :due_on, null: false
      t.references :owner, null: false, foreign_key: { to_table: :users }
      t.references :subject, polymorphic: true, index: false
      t.datetime :completed_at

      t.timestamps
    end
    add_index :tasks, %i[completed_at due_on]
    add_index :tasks, %i[subject_type subject_id completed_at]
  end
end
