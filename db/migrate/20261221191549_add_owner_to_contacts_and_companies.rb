# An optional owner on contacts and companies. Existing rows keep none.
class AddOwnerToContactsAndCompanies < ActiveRecord::Migration[8.1]
  def change
    add_reference :contacts, :owner, foreign_key: { to_table: :users, on_delete: :nullify }
    add_reference :companies, :owner, foreign_key: { to_table: :users, on_delete: :nullify }
  end
end
