require "pathname"

module Rapport
  # Where every SQLite database and uploaded file lives. RAPPORT_DATA overrides
  # it; unset, it is storage/ in the app root, as Rails ships. Loaded before
  # Rails boots so config/database.yml and config/storage.yml can use it.
  module DataDir
    APP_ROOT = File.expand_path("../..", __dir__)

    def self.path(*parts)
      base = ENV["RAPPORT_DATA"].to_s.strip
      base = "storage" if base.empty?
      Pathname.new(File.expand_path(base, APP_ROOT)).join(*parts)
    end

    # Database files hold everything: readable by the account that runs
    # rapport only (0600), like backups. SQLite creates them by the umask,
    # usually 0644, and gives -wal and -shm the main file's mode.
    def self.make_private(path)
      return if path.to_s.empty?

      [ "", "-wal", "-shm", "-journal" ].each do |suffix|
        file = "#{path}#{suffix}"
        File.chmod(0o600, file) if File.file?(file) && (File.stat(file).mode & 0o077).nonzero?
      end
    rescue SystemCallError
      nil
    end

    # Prepended to the SQLite adapter (config/initializers/private_data_files.rb):
    # each new connection makes its database files private.
    module PrivateDatabaseFiles
      private
        def configure_connection
          super
          DataDir.make_private(@raw_connection.filename("main"))
        end
    end
  end
end
