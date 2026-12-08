# A saved view may group its rows by one field, with a count (and a value
# total for deals) per group.
class AddGroupByToSavedViews < ActiveRecord::Migration[8.1]
  def change
    add_column :saved_views, :group_by, :string
  end
end
