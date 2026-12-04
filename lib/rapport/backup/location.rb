require "find"

module Rapport
  module Backup
    # Where one install keeps what a backup holds: the primary database, the
    # Active Storage root, the rebuildable databases and the server's pid file.
    Location = Data.define(:database, :uploads_root, :rebuildable_databases, :pid_file) do
      # The paths of the running Rails environment.
      def self.current
        configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env)
        primary = configs.find { |c| c.name == "primary" } || configs.first
        service = ActiveStorage::Blob.service
        new(
          database: File.expand_path(primary.database),
          uploads_root: service.respond_to?(:root) ? File.expand_path(service.root) : nil,
          rebuildable_databases: (configs - [ primary ]).map { |c| File.expand_path(c.database) },
          pid_file: File.expand_path(ENV.fetch("PIDFILE", "tmp/pids/server.pid"), Rails.root)
        )
      end

      def data_dir
        File.dirname(database)
      end

      def database?
        File.file?(database) && File.size(database).positive?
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

      # The pid of a running server, when the pid file names a live process.
      def running_server_pid
        pid = File.read(pid_file).to_i if File.file?(pid_file)
        return nil unless pid&.positive?

        Process.kill(0, pid)
        pid
      rescue Errno::ESRCH
        nil
      rescue Errno::EPERM
        pid
      end
    end
  end
end
