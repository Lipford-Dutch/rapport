# Follow-up task schedules (M17): a named list of steps, each a day offset and a
# task title, started on a deal or contact by hand or when a deal is won or lost.
# A run records one start on one record; the tasks it creates are ordinary tasks.
class CreateTaskSchedulesAndRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :task_schedules do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :start_trigger, null: false, default: "manual"
      t.json :steps, null: false, default: []
      t.string :pack_name
      t.datetime :archived_at
      t.timestamps
    end
    add_index :task_schedules, :key, unique: true
    add_index :task_schedules, [ :start_trigger, :archived_at ]

    create_table :schedule_runs do |t|
      t.references :task_schedule, null: false, foreign_key: true
      t.references :subject, polymorphic: true, null: false
      t.references :started_by, foreign_key: { to_table: :users }
      t.date :started_on, null: false
      t.datetime :stopped_at
      t.timestamps
    end
  end
end
