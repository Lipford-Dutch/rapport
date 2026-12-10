class CreateDomainEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :domain_events do |t|
      t.string :event_type, null: false
      t.string :subject_type, null: false
      t.integer :subject_id, null: false
      t.references :actor, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :agent_name
      t.json :payload, default: {}, null: false
      t.string :dedup_key
      t.datetime :occurred_at, null: false
      t.datetime :created_at, null: false
    end

    add_index :domain_events, [ :event_type, :id ]
    add_index :domain_events, :occurred_at
    add_index :domain_events, [ :subject_type, :subject_id ]
    add_index :domain_events, :dedup_key, unique: true, where: "dedup_key IS NOT NULL"
  end
end
