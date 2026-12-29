require "sqlite3"

module Rapport
  module Backup
    # Event ids a poller has seen must never come back after a restore: the
    # restored data's sequences are moved past the highest id the data folder
    # had before, and the events feed gets a new epoch so a poller knows to
    # start over (WorkspaceSetting "events_epoch", read by the API). Session ids
    # must not come back either: a sign-in cookie holds one.
    module Sequences
      TABLES = %w[domain_events link_outbox_events sessions].freeze
      EPOCH_KEY = "events_epoch".freeze

      module_function

      # The highest id each table has used, deleted rows included, or {} when
      # the database is missing or cannot be read.
      def high_water(path)
        return {} unless File.file?(path) && File.size(path).positive?

        SQLite3::Database.open(path, readonly: true) do |db|
          TABLES.each_with_object({}) do |table, found|
            found[table] = used(db, table) if table?(db, table)
          end
        end
      rescue SQLite3::Exception
        {}
      end

      # Advances each sequence past `before` and writes a new epoch, which is
      # returned (nil when the database has no settings table yet). Session ids
      # also move past the clock, in seconds: on a new machine `before` is empty,
      # and cookies the lost one signed after the backup may still be around.
      def advance!(path, before, now: Time.now.utc)
        before = before.merge("sessions" => [ before["sessions"].to_i, now.to_i ].max)
        SQLite3::Database.open(path) do |db|
          db.busy_timeout = 5_000
          epoch = nil
          db.transaction do
            TABLES.each { |table| advance_table(db, table, before[table].to_i) if table?(db, table) }
            epoch = write_epoch(db, now)
          end
          epoch
        end
      rescue SQLite3::Exception => e
        raise Refused, "the data was restored, but event and session ids could not be moved on (#{e.message}); run the restore again"
      end

      def used(db, table)
        seq = table?(db, "sqlite_sequence") ? db.get_first_value("SELECT seq FROM sqlite_sequence WHERE name = ?", [ table ]).to_i : 0
        [ seq, db.get_first_value("SELECT MAX(id) FROM #{table}").to_i ].max
      end

      def advance_table(db, table, floor)
        target = [ used(db, table), floor ].max
        return if target.zero?

        if db.get_first_value("SELECT 1 FROM sqlite_sequence WHERE name = ?", [ table ])
          db.execute("UPDATE sqlite_sequence SET seq = ? WHERE name = ?", [ target, table ])
        else
          db.execute("INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)", [ table, target ])
        end
      end

      # The restore time in seconds, or one more than the epoch restored when
      # that is later (a clock set back must not repeat an epoch).
      def write_epoch(db, now)
        return nil unless table?(db, "workspace_settings")

        restored = db.get_first_value("SELECT value FROM workspace_settings WHERE key = ?", [ EPOCH_KEY ]).to_i
        epoch = [ now.to_i, restored + 1 ].max.to_s
        stamp = now.strftime("%Y-%m-%d %H:%M:%S.%6N")
        db.execute("INSERT INTO workspace_settings (key, value, created_at, updated_at) VALUES (?, ?, ?, ?) " \
          "ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at",
          [ EPOCH_KEY, epoch, stamp, stamp ])
        epoch
      end

      def table?(db, name)
        db.get_first_value("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [ name ])
      end
    end
  end
end
