# A task a schedule created knows its run (so stopping the run can remove what
# is still open) and the message template its step suggests.
class AddScheduleRunAndTemplateKeyToTasks < ActiveRecord::Migration[8.1]
  def change
    add_reference :tasks, :schedule_run, foreign_key: true
    add_column :tasks, :template_key, :string
  end
end
