require "fileutils"

module Rapport
  # An exclusive flock on server.lock inside the data folder. A web server
  # holds it for the life of its process, and a restore holds it while it
  # replaces the data, so neither runs under the other. The OS releases the
  # lock when the process exits or crashes, so nothing stale can linger.
  module ServerLock
    FILENAME = "server.lock"

    class << self
      # Through any symlink, so two spellings of one folder share one lock.
      def path(data_dir = DataDir.path)
        dir = data_dir.to_s
        dir = File.realpath(dir) if File.directory?(dir)
        File.join(dir, FILENAME)
      end

      # Taken by the web server at boot. A server that cannot take it still
      # starts (a second server on the same data, a folder that cannot hold
      # locks) and says why; only a restore is ever refused.
      def acquire!(data_dir = DataDir.path, warn_to: $stderr)
        return @file if @file && !@file.closed?

        file = open_lock(data_dir)
        if file.flock(File::LOCK_EX | File::LOCK_NB)
          @file = file
        else
          file.close
          warn_to.puts "rapport: #{path(data_dir)} is held by another server or a restore in progress; " \
            "a restore will not see this server"
          nil
        end
      rescue SystemCallError => e
        warn_to.puts "rapport: no server lock in #{data_dir} (#{e.message}); a restore will not see this server"
        nil
      end

      # Runs the block holding the lock; nil without running it when a server
      # (or another restore) holds it. A folder that cannot hold a lock at all
      # cannot have a locked server either, so the block runs.
      def exclusively(data_dir = DataDir.path)
        file = begin
          open_lock(data_dir)
        rescue SystemCallError
          return [ yield ]
        end
        begin
          return nil unless file.flock(File::LOCK_EX | File::LOCK_NB)
        rescue SystemCallError
          return [ yield ]
        end
        [ yield ]
      ensure
        file&.close
      end

      def held?(data_dir = DataDir.path)
        return false unless File.exist?(path(data_dir))

        exclusively(data_dir) { true }.nil?
      end

      private
        def open_lock(data_dir)
          lock_path = path(data_dir)
          FileUtils.mkdir_p(File.dirname(lock_path))
          File.open(lock_path, File::RDWR | File::CREAT, 0o600)
        end
    end
  end
end
