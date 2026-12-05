require "sqlite3"

module Rapport
  module Backup
    # A consistent copy of a live SQLite database made with VACUUM INTO, which
    # reads inside one transaction, so writers elsewhere never tear the copy.
    module Snapshot
      BUSY_TIMEOUT_MS = 10_000

      module_function

      def copy(source, target)
        db = SQLite3::Database.new(source)
        db.busy_timeout = BUSY_TIMEOUT_MS
        db.execute("VACUUM INTO ?", [ target ])
      rescue SQLite3::NotADatabaseException, SQLite3::CorruptException => e
        raise Invalid, "the database at #{source} is damaged (#{e.message})"
      rescue SQLite3::ReadOnlyException => e
        raise Refused, "the data folder #{File.dirname(source)} is read-only (#{e.message})"
      rescue SQLite3::Exception => e
        raise Refused, "the database at #{source} cannot be read (#{e.message})"
      ensure
        db&.close
      end

      # The newest applied migration, or raises Invalid for a file that is not
      # a healthy rapport database.
      def schema_version(path)
        db = SQLite3::Database.new(path, readonly: true)
        result = db.get_first_value("PRAGMA integrity_check")
        raise Invalid, "the database in the backup is damaged (#{result})" unless result == "ok"

        versions = db.execute("SELECT version FROM schema_migrations").flatten.map(&:to_i)
        raise Invalid, "the database in the backup has no migrations" if versions.empty?

        versions.max
      rescue SQLite3::Exception => e
        raise Invalid, "the database in the backup cannot be read: #{e.message}"
      ensure
        db&.close
      end
    end
  end
end
