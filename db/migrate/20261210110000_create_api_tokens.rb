class CreateApiTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :api_tokens do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :agent_label
      t.string :access_level, null: false, default: "read_write"
      t.string :prefix, null: false
      t.string :digest, null: false
      t.datetime :expires_at
      t.datetime :last_used_at
      t.datetime :revoked_at
      t.timestamps
    end

    add_index :api_tokens, :digest, unique: true
    add_index :api_tokens, %i[user_id revoked_at]
  end
end
