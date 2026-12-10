class AddCreatedByToSavedViews < ActiveRecord::Migration[8.1]
  # Nil for a pack's views and for views made before this column existed; only
  # an owner may delete those.
  def change
    add_reference :saved_views, :created_by, foreign_key: { to_table: :users }
  end
end
