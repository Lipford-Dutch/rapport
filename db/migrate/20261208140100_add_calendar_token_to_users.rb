require "securerandom"

# A private, unguessable token per member for the read-only .ics task feed.
class AddCalendarTokenToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :calendar_token, :string

    select_values("SELECT id FROM users").each do |id|
      execute "UPDATE users SET calendar_token = #{quote(SecureRandom.urlsafe_base64(24))} WHERE id = #{Integer(id)}"
    end

    change_column_null :users, :calendar_token, false
    add_index :users, :calendar_token, unique: true
  end

  def down
    remove_index :users, :calendar_token
    remove_column :users, :calendar_token
  end
end
