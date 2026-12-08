# A pack can hide one of its stages: it keeps its deals but leaves the board
# and stage pickers once it is empty (packs/auto-dealer/PROPOSALS.md #6).
class AddHiddenToStages < ActiveRecord::Migration[8.1]
  def change
    add_column :stages, :hidden, :boolean, default: false, null: false
  end
end
