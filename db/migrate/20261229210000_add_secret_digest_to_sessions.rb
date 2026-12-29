# A session's cookie carries a secret of its own (Session). The sessions from
# before have none to check, so they end: everyone signs in once more.
#
# Plain SQL, because Rails would rebuild the table to add a NOT NULL column,
# which resets its id counter (see Restorer#end_sessions). SQLite allows it on
# an empty table.
class AddSecretDigestToSessions < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM sessions"
    execute "ALTER TABLE sessions ADD COLUMN secret_digest varchar NOT NULL"
  end

  def down
    execute "DELETE FROM sessions"
    execute "ALTER TABLE sessions DROP COLUMN secret_digest"
  end
end
