require "fileutils"

module Rapport
  # A flock on server.lock inside the data folder. A web server and a stdio
  # MCP server hold it shared for the life of their process, so several can
  # run together; a restore takes it exclusively while it replaces the data,
  # so it never runs under any of them. Each holder appends "pid<TAB>what" to
  # the file so a refused restore can say what is running. The OS releases the
  # lock when the process exits or crashes, so nothing stale can linger.
  module ServerLock
    FILENAME = "server.lock"

    # A process that must not run without the lock could not take it.
    class Busy < StandardError; end

    class << self
      # Through any symlink, so two spellings of one folder share one lock.
      def path(data_dir = DataDir.path)
        dir = data_dir.to_s
        dir = File.realpath(dir) if File.directory?(dir)
        File.join(dir, FILENAME)
      end

      # Taken by the web server at boot and by bin/rapport mcp. A web server
      # that cannot take it still starts and says why (strict: false); the MCP
      # server refuses (strict: true raises Busy). A folder that cannot hold
      # locks at all cannot have a restore holding one either.
      def acquire!(data_dir = DataDir.path, warn_to: $stderr, holder: "the web server", strict: false)
        return @file if @file && !@file.closed?

        file = open_lock(data_dir)
        if file.flock(File::LOCK_SH | File::LOCK_NB)
          register(file, holder)
          @file = file
        else
          file.close
          raise Busy, "a restore is in progress on #{File.dirname(path(data_dir))}; try again when it ends" if strict

          warn_to.puts "rapport: #{path(data_dir)} is held by a restore in progress; a restore will not see this server"
          nil
        end
      rescue SystemCallError => e
        warn_to.puts "rapport: no server lock in #{data_dir} (#{e.message}); a restore will not see this server"
        nil
      end

      # Runs the block holding the lock exclusively; nil without running it
      # when a server, an MCP server or another restore holds it. The holder
      # list is cleared, since nothing else holds the lock. A folder that
      # cannot hold a lock at all cannot have a locked server either.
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
        file.truncate(0) rescue nil
        [ yield ]
      ensure
        file&.close
      end

      def held?(data_dir = DataDir.path)
        return false unless File.exist?(path(data_dir))

        exclusively(data_dir) { true }.nil?
      end

      # What holds the lock now, as "rapport mcp (pid 12)", from the holders
      # that registered and are still alive.
      def holders(data_dir = DataDir.path)
        File.readlines(path(data_dir), chomp: true).filter_map do |line|
          pid, what = line.split("\t", 2)
          next unless pid.to_s.match?(/\A\d+\z/) && alive?(pid.to_i)

          "#{what} (pid #{pid})"
        end.uniq
      rescue SystemCallError
        []
      end

      private
        def open_lock(data_dir)
          lock_path = path(data_dir)
          FileUtils.mkdir_p(File.dirname(lock_path))
          File.open(lock_path, File::RDWR | File::CREAT, 0o600)
        end

        def register(file, holder)
          File.open(file.path, "a", 0o600) { |f| f.write("#{Process.pid}\t#{holder.to_s.tr("\t\n", '  ')}\n") }
        rescue SystemCallError
          nil
        end

        def alive?(pid)
          Process.kill(0, pid)
          true
        rescue Errno::EPERM
          true
        rescue Errno::ESRCH, RangeError
          false
        end
    end
  end
end
