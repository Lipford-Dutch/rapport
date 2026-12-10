class CreateWebhooksAndDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :webhooks do |t|
      t.string :name, null: false
      t.string :url, null: false
      t.string :secret, null: false
      t.json :event_types, default: [], null: false
      t.boolean :active, default: true, null: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :last_delivered_at
      t.integer :last_status_code
      t.text :last_error
      t.integer :consecutive_failures, default: 0, null: false
      t.timestamps
    end

    add_index :webhooks, :active

    create_table :webhook_deliveries do |t|
      t.references :webhook, null: false, foreign_key: { on_delete: :cascade }
      t.references :domain_event, foreign_key: { on_delete: :nullify }
      t.string :event_id, null: false
      t.string :event_type, null: false
      t.json :payload, default: {}, null: false
      t.string :status, default: "pending", null: false
      t.integer :attempt_count, default: 0, null: false
      t.integer :response_code
      t.text :response_body
      t.text :error_message
      t.integer :duration_ms
      t.datetime :delivered_at
      t.timestamps
    end

    add_index :webhook_deliveries, [ :webhook_id, :created_at ]
    add_index :webhook_deliveries, :status
  end
end
