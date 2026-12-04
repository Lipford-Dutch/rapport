class AddCustomValuesToContactsAndCompanies < ActiveRecord::Migration[8.1]
  def change
    add_column :contacts, :custom_values, :json, null: false, default: {}
    add_column :companies, :custom_values, :json, null: false, default: {}
  end
end
