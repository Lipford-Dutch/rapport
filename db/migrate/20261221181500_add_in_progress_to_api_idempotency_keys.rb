class AddInProgressToApiIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    add_column :api_idempotency_keys, :in_progress, :boolean, default: false, null: false
  end
end
