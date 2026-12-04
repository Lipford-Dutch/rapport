class AddPackNameToCustomFields < ActiveRecord::Migration[8.1]
  def change
    add_column :custom_fields, :pack_name, :string
  end
end
