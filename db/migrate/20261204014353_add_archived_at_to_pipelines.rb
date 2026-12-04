# Pipelines are archived, never deleted, like every other record.
class AddArchivedAtToPipelines < ActiveRecord::Migration[8.1]
  def change
    add_column :pipelines, :archived_at, :datetime
  end
end
