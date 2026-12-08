# A stage's chance of closing as won, 0 to 100, for the weighted forecast.
# Nil means unset; the reports page counts such a stage at 100%.
class AddProbabilityToStages < ActiveRecord::Migration[8.1]
  def change
    add_column :stages, :probability, :integer
  end
end
