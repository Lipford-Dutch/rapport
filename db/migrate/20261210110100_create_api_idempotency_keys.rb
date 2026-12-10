class CreateApiIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :api_idempotency_keys do |t|
      t.references :api_token, null: false, foreign_key: true
      t.string :idempotency_key, null: false
      t.string :http_method, null: false
      t.string :request_path, null: false
      t.string :request_fingerprint, null: false
      t.integer :response_status, null: false
      t.string :response_content_type, null: false
      t.text :response_body, null: false
      t.datetime :expires_at, null: false
      t.datetime :created_at, null: false
    end

    add_index :api_idempotency_keys, %i[api_token_id idempotency_key], unique: true
    add_index :api_idempotency_keys, :expires_at
  end
end
