# How many days an open deal may sit in a stage without a member-written
# activity before it is flagged as rotting. Nil means the stage never rots.
class AddRottingDaysToStages < ActiveRecord::Migration[8.1]
  def change
    add_column :stages, :rotting_days, :integer
  end
end
