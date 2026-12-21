class AddStatusToLinkedRecords < ActiveRecord::Migration[8.1]
  def change
    add_column :linked_records, :status, :string, default: "accepted", null: false
  end
end
