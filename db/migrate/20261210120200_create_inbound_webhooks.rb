class CreateInboundWebhooks < ActiveRecord::Migration[8.1]
  def change
    create_table :inbound_webhooks do |t|
      t.string :name, null: false
      t.string :token, null: false
      t.string :signing_secret
      t.boolean :active, default: true, null: false
      t.references :default_owner, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :default_pipeline, foreign_key: { to_table: :pipelines, on_delete: :nullify }
      t.references :default_stage, foreign_key: { to_table: :stages, on_delete: :nullify }
      t.json :default_tags, default: [], null: false
      t.boolean :create_deal, default: false, null: false
      t.boolean :create_activity, default: true, null: false
      t.integer :received_count, default: 0, null: false
      t.datetime :last_received_at
      t.timestamps
    end

    add_index :inbound_webhooks, :token, unique: true
    add_index :inbound_webhooks, :active
  end
end
