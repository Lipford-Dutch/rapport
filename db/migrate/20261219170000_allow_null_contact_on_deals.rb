class AllowNullContactOnDeals < ActiveRecord::Migration[8.1]
  def change
    change_column_null :deals, :contact_id, true
    remove_foreign_key :deals, :contacts
    add_foreign_key :deals, :contacts, on_delete: :nullify
  end
end
