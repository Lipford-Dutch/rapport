require "puma/plugin"
require "sqlite3"

# The desktop server keeps its live-update database to itself while it runs.
# SQLite keeps an exclusive lock after the first write transaction, even when
# there is nothing to commit. Closing the process releases it, also on a crash.
Puma::Plugin.create do
  def start(launcher)
    launcher.events.after_booted do
      path = Rapport::DataDir.path("production_cable.sqlite3")
      @database = SQLite3::Database.new(path.to_s, flags: SQLite3::Constants::Open::READWRITE)
      @database.execute_batch("PRAGMA locking_mode=EXCLUSIVE; BEGIN IMMEDIATE; COMMIT")
    end
  end
end
