require "fileutils"

module Rapport
  # Holds an exclusive non-blocking flock on server.lock inside the data folder
  # for the life of a web server process. The OS releases the lock automatically
  # when the process exits or crashes, so no stale lock file can linger.
  module ServerLock
    FILENAME = "server.lock"

    class << self
      def path(data_dir = DataDir.path)
        File.join(data_dir.to_s, FILENAME)
      end

      def acquire!(data_dir = DataDir.path)
        return @file if @file && !@file.closed?

        lock_path = path(data_dir)
        FileUtils.mkdir_p(File.dirname(lock_path))
        file = File.open(lock_path, File::RDWR | File::CREAT, 0o600)
        file.flock(File::LOCK_EX | File::LOCK_NB)
        @file = file
      end

      def held?(data_dir = DataDir.path)
        lock_path = path(data_dir)
        return false unless File.exist?(lock_path)

        File.open(lock_path, File::RDONLY) do |file|
          if file.flock(File::LOCK_EX | File::LOCK_NB)
            file.flock(File::LOCK_UN)
            false
          else
            true
          end
        end
      rescue Errno::ENOENT
        false
      end
    end
  end
end
