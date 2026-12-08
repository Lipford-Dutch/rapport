class AddPinnedAtToActivities < ActiveRecord::Migration[8.1]
  def change
    add_column :activities, :pinned_at, :datetime
    add_index :activities, [ :subject_type, :subject_id, :pinned_at ]
  end
end
