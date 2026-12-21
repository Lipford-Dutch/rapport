class AddNotesAndDueTimeToTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :notes, :text
    add_column :tasks, :due_time, :string
  end
end
