class AddIndexOnContactsEmail < ActiveRecord::Migration[8.1]
  # Imports and the duplicate check look contacts up by email.
  def change
    add_index :contacts, :email
  end
end
