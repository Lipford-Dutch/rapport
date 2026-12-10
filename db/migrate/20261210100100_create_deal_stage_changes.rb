class CreateDealStageChanges < ActiveRecord::Migration[8.1]
  def up
    # Plain foreign keys, with no on_delete: SQLite rebuilds a table to change a
    # column, and dropping the old copy of deals or users inside a migration's
    # transaction would fire a cascade and wipe this history.
    create_table :deal_stage_changes do |t|
      t.references :deal, null: false, index: false, foreign_key: true
      # Nil for the stage a deal was made in.
      t.references :from_stage, index: false, foreign_key: { to_table: :stages }
      t.references :to_stage, null: false, index: false, foreign_key: { to_table: :stages }
      t.references :changed_by, index: false, foreign_key: { to_table: :users }
      t.string :agent_name
      t.datetime :changed_at, null: false
      t.index [ :deal_id, :changed_at ]
      t.index [ :to_stage_id, :changed_at ]
    end

    # Deals made before this table start their history at the stage they are in,
    # from the last move on their timeline or, with none, from when they were made.
    execute <<~SQL
      INSERT INTO deal_stage_changes (deal_id, to_stage_id, changed_at)
      SELECT deals.id, deals.stage_id, COALESCE(
        (SELECT MAX(activities.occurred_at) FROM activities
         WHERE activities.subject_type = 'Deal' AND activities.subject_id = deals.id
           AND activities.system_entry = 1 AND activities.body LIKE 'Moved from %'),
        deals.created_at)
      FROM deals
    SQL
  end

  def down
    drop_table :deal_stage_changes
  end
end
