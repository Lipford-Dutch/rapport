require "find"
require "sqlite3"

module Rapport
  module Backup
    # Where one install keeps what a backup holds: the primary database, the
    # Active Storage root and the rebuildable databases.
    Location = Data.define(:database, :uploads_root, :rebuildable_databases) do
      # The paths of the running Rails environment.
      def self.current
        configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env)
        primary = configs.find { |c| c.name == "primary" } || configs.first
        service = ActiveStorage::Blob.service
        new(
          database: File.expand_path(primary.database),
          uploads_root: service.respond_to?(:root) ? File.expand_path(service.root) : nil,
          rebuildable_databases: (configs - [ primary ]).map { |c| File.expand_path(c.database) }
        )
      end

      def data_dir
        File.dirname(database)
      end

      def lock_file
        Rapport::ServerLock.path(data_dir)
      end

      # True when the database holds a schema or cannot be opened as SQLite
      # (damaged files still need --force and a raw safety copy). A missing,
      # zero-byte, or schema-less SQLite file is treated as empty.
      def database?
        return false unless File.file?(database) && File.size(database).positive?
        return true if File.file?("#{database}-wal") && File.size("#{database}-wal").positive?

        uri = "file:#{database.gsub('%', '%25').gsub('?', '%3F').gsub('#', '%23')}?immutable=1"
        db = SQLite3::Database.new(uri, readonly: true)
        !db.get_first_value("SELECT 1 FROM sqlite_master LIMIT 1").nil?
      rescue SQLite3::Exception
        true
      ensure
        db&.close
      end

      # Blob files under the uploads root, as [member name, absolute path].
      def upload_files
        return [] unless uploads_root && File.directory?(uploads_root)

        found = []
        Dir.glob("[0-9a-z][0-9a-z]/[0-9a-z][0-9a-z]/*", base: uploads_root).sort.each do |relative|
          name = "uploads/#{relative}"
          path = File.join(uploads_root, relative)
          found << [ name, path ] if Backup.upload_member?(name) && File.file?(path) && !File.symlink?(path)
        end
        found
      end

      def server_running?
        Rapport::ServerLock.held?(data_dir)
      end
    end
  end
end
