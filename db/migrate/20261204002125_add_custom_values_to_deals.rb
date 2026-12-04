class AddCustomValuesToDeals < ActiveRecord::Migration[8.1]
  def change
    add_column :deals, :custom_values, :json, null: false, default: {}
  end
end
