# Link v1 (Lipford-Dutch app-to-app protocol): this install's identity,
# one-use pairing codes, connections with their own credentials, links between
# local records and a peer's records, the event outbox and the inbound dedupe
# table. Timeline entries written for a peer's events remember the event id.
class CreateLinkV1Tables < ActiveRecord::Migration[8.1]
  def change
    create_table :link_identities do |t|
      t.integer :singleton, default: 1, null: false
      t.string :instance_id, null: false
      t.timestamps
    end
    add_index :link_identities, :singleton, unique: true

    create_table :link_connections do |t|
      t.string :public_id, null: false
      t.string :role, null: false
      t.string :peer_app, null: false
      t.string :peer_version, null: false
      t.string :peer_instance_id, null: false
      t.string :peer_origin, null: false
      t.string :peer_server_origin
      t.boolean :peer_receives_push, default: true, null: false
      t.string :local_origin, null: false
      t.string :local_server_origin
      t.boolean :local_receives_push, default: true, null: false
      t.string :status, default: "active", null: false
      t.string :status_reason
      t.datetime :paused_at
      t.datetime :revoked_at
      # Tokens this install issued are kept as SHA-256 digests only; the
      # credentials it must present or use are encrypted at rest.
      t.string :inbound_token_digest
      t.text :inbound_signing_secret_ciphertext
      t.text :outbound_token_ciphertext
      t.text :outbound_signing_secret_ciphertext
      t.json :scopes_granted_to_peer, default: [], null: false
      t.json :scopes_granted_by_peer, default: [], null: false
      t.boolean :allow_private, default: false, null: false
      t.boolean :share_deal_value, default: false, null: false
      t.string :pull_cursor
      t.datetime :last_pulled_at
      t.text :last_error
      t.datetime :last_error_at
      t.integer :consecutive_dead_deliveries, default: 0, null: false
      t.boolean :peer_revoke_pending, default: false, null: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
    add_index :link_connections, :public_id, unique: true
    add_index :link_connections, :inbound_token_digest, unique: true
    add_index :link_connections, :peer_instance_id
    add_index :link_connections, :status

    create_table :link_pairing_codes do |t|
      t.string :lookup, null: false
      t.string :code_digest, null: false
      t.json :scopes, default: [], null: false
      t.boolean :allow_private, default: false, null: false
      t.boolean :receives_push, default: true, null: false
      t.string :local_origin, null: false
      t.string :local_server_origin
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :voided_at
      t.integer :failed_attempts, default: 0, null: false
      t.references :link_connection, foreign_key: { on_delete: :nullify }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
    add_index :link_pairing_codes, :lookup, unique: true

    create_table :linked_records do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.string :subject_type, null: false
      t.integer :subject_id, null: false
      t.string :remote_app, null: false
      t.string :remote_type, null: false
      t.string :remote_id, null: false
      t.string :remote_url, null: false
      t.string :remote_title
      t.string :created_from, default: "local", null: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.json :preview
      t.string :preview_state
      t.datetime :preview_fetched_at
      t.integer :preview_cache_seconds, default: 300, null: false
      t.datetime :preview_attempted_at
      t.timestamps
    end
    add_index :linked_records, %i[link_connection_id subject_type subject_id remote_type remote_id],
      unique: true, name: "index_linked_records_uniqueness"
    add_index :linked_records, %i[subject_type subject_id]
    add_index :linked_records, %i[link_connection_id remote_type remote_id], name: "index_linked_records_on_remote"

    create_table :link_outbox_events do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.string :event_id, null: false
      t.string :event_type, null: false
      t.string :subject_type
      t.integer :subject_id
      # The exact bytes sent; a signature is made over them on every attempt.
      t.text :body, null: false
      t.datetime :occurred_at, null: false
      t.string :delivery_state, default: "pending", null: false
      t.integer :attempts, default: 0, null: false
      t.datetime :next_attempt_at
      t.datetime :delivered_at
      t.integer :last_status
      t.text :last_error
      t.timestamps
    end
    add_index :link_outbox_events, :event_id, unique: true
    add_index :link_outbox_events, %i[link_connection_id id]
    add_index :link_outbox_events, :delivery_state

    create_table :link_received_events do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.string :event_id, null: false
      t.string :event_type, null: false
      t.string :received_via, null: false
      t.text :body, null: false
      t.datetime :processed_at
      t.string :outcome
      t.timestamps
    end
    add_index :link_received_events, %i[link_connection_id event_id], unique: true

    add_column :activities, :link_event_id, :string
    add_column :activities, :link_url, :string
    add_index :activities, %i[link_event_id subject_type subject_id], unique: true,
      where: "link_event_id IS NOT NULL", name: "index_activities_on_link_event_and_subject"
  end
end
