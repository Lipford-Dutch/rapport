require "fileutils"
require "securerandom"
require "tmpdir"

module Rapport
  module Backup
    # Restores an archive: checks it completely in a staging folder first, then
    # (with force, after a safety copy of the current data) swaps the files in
    # and hands over to the database step (migrations, search index).
    class Restorer
      # Above any id counted up from 1, with half of SQLite's range left to grow.
      SESSION_ID_START = (2**40..2**62)

      Result = Data.define(:manifest, :safety_copy, :events_epoch, :event_ids_after)

      def self.restore(location, archive, **options)
        new(location, archive, **options).restore
      end

      def initialize(location, archive, app_schema_version:, force: false, keep_connections: false, database: Database, archive_label: nil)
        @location = location
        @archive = File.expand_path(archive)
        @archive_label = archive_label
        @app_schema_version = app_schema_version
        @force = force
        @keep_connections = keep_connections
        @database = database
      end

      def restore
        raise NotFound, "no file #{@archive}" unless File.file?(@archive)

        FileUtils.mkdir_p(@location.data_dir)
        # The server's lock is held for the whole restore, not just looked at:
        # a server already running refuses it, and none can take the lock
        # while the files are being replaced.
        result = Rapport::ServerLock.exclusively(@location.data_dir) { restore_locked }
        raise Refused, refused_message unless result

        result.first
      end

      private
        # Names what holds the lock when it registered itself (bin/rapport mcp,
        # a web server); a desktop MCP client keeps one running all day.
        def refused_message
          running = Rapport::ServerLock.holders(@location.data_dir)
          what = running.any? ? "#{running.join(', ')} #{running.size == 1 ? 'is' : 'are'} running" : "a server is running"
          "#{what} against #{@location.data_dir}; stop it first"
        end

        def restore_locked
          Dir.mktmpdir(".restore-", @location.data_dir) do |staging|
            manifest = Reader.extract(@archive, staging, label: @archive_label)
            check_schema!(manifest, File.join(staging, DATABASE))
            refuse_overwrite! if @location.database? && !@force
            pause_webhooks(File.join(staging, DATABASE)) unless @keep_connections
            end_sessions(File.join(staging, DATABASE))
            safety = safety_copy if @location.database?
            before = Sequences.high_water(@location.database)
            @database.disconnect
            swap(staging)
            @database.prepare
            epoch = Sequences.advance!(@location.database, before)
            Result.new(manifest: manifest, safety_copy: safety, events_epoch: epoch,
              event_ids_after: before["domain_events"].to_i)
          end
        end

        # Pause before swapping files so even a failed migration leaves no live
        # hooks: outbound webhooks, and every Link v1 connection not revoked
        # (paused for "restore"), so a restored copy can never post as the live
        # install (Link v1 SPEC §6.3).
        def pause_webhooks(path)
          SQLite3::Database.new(path) do |db|
            # Archives from before outbound webhooks or Link have no such tables.
            if table?(db, "webhooks")
              db.execute("UPDATE webhooks SET active = 0 WHERE active = 1")
            end
            if table?(db, "link_connections")
              now = Time.now.utc.strftime("%Y-%m-%d %H:%M:%S.%6N")
              db.execute("UPDATE link_connections SET status = 'paused', status_reason = 'restore', paused_at = ?, " \
                "updated_at = ? WHERE status != 'revoked'", [ now, now ])
            end
          end
        rescue SQLite3::Exception => e
          raise Invalid, "cannot pause outbound webhooks and connections: #{e.message}"
        end

        # The sign-in cookie names a session by id, so an id given out before
        # must never name a session made after. Everyone signs in again
        # (--keep-connections or not), and the ids go on from a random point: a
        # new machine cannot know which ids the lost one gave out, and one
        # archive can be restored twice. Done before the swap, so nothing that
        # fails after it leaves an old session or the old counter behind.
        def end_sessions(path)
          SQLite3::Database.new(path) do |db|
            next unless table?(db, "sessions")

            db.transaction do
              db.execute("DELETE FROM sessions")
              db.execute("DELETE FROM sqlite_sequence WHERE name = 'sessions'")
              db.execute("INSERT INTO sqlite_sequence (name, seq) VALUES ('sessions', ?)", [ SecureRandom.random_number(SESSION_ID_START) ])
            end
          end
        rescue SQLite3::Exception => e
          raise Invalid, "cannot end the backup's sign-in sessions: #{e.message}"
        end

        def table?(db, name)
          db.get_first_value("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [ name ])
        end

        def refuse_overwrite!
          raise Refused, "#{@location.database} already holds data; pass --force to replace it " \
            "(a safety copy of the current data is written first)"
        end

        def check_schema!(manifest, staged_database)
          version = Snapshot.schema_version(staged_database)
          unless version == manifest.schema_version
            raise Invalid, "the database's schema version #{version} differs from the manifest's #{manifest.schema_version}"
          end
          return if version <= @app_schema_version

          raise Refused, "the backup's schema version #{version} is newer than this app's #{@app_schema_version}; update rapport first"
        end

        def safety_copy
          stamp = Time.now.utc.strftime("%Y%m%d-%H%M%S")
          path = File.join(@location.data_dir, "pre-restore-#{stamp}.tar.gz")
          path = File.join(@location.data_dir, "pre-restore-#{stamp}-#{Process.pid}.tar.gz") if File.exist?(path)
          Writer.create(@location, path)
          path
        rescue Invalid
          raw_safety_copy(stamp)
        end

        # The current database cannot be read as SQLite, so no archive can be
        # made of it; restoring is the way out. Its files and the uploads are
        # copied as they are instead.
        def raw_safety_copy(stamp)
          dir = File.join(@location.data_dir, "pre-restore-#{stamp}-damaged")
          dir += "-#{Process.pid}" if File.exist?(dir)
          FileUtils.mkdir_p(dir)
          [ "", "-wal", "-shm", "-journal" ].each do |suffix|
            source = @location.database + suffix
            FileUtils.cp(source, File.join(dir, File.basename(source))) if File.file?(source)
          end
          @location.upload_files.each do |name, source|
            target = File.join(dir, name)
            FileUtils.mkdir_p(File.dirname(target))
            FileUtils.cp(source, target)
          end
          dir
        end

        def swap(staging)
          database = @location.database
          remove_sqlite(database)
          File.rename(File.join(staging, DATABASE), database)
          replace_uploads(staging)
          @location.rebuildable_databases.each { |path| remove_sqlite(path, main: true) }
        end

        # A stale -wal next to a swapped-in database would be replayed onto it.
        def remove_sqlite(path, main: false)
          suffixes = %w[-wal -shm -journal]
          suffixes = [ "", *suffixes ] if main
          suffixes.each { |suffix| FileUtils.rm_f(path + suffix) }
        end

        def replace_uploads(staging)
          root = @location.uploads_root
          return unless root

          @location.upload_files.each { |_name, path| File.delete(path) }
          remove_empty_upload_dirs(root)
          Dir.glob("uploads/*/*/*", base: staging).each do |relative|
            target = File.join(root, relative.delete_prefix("uploads/"))
            FileUtils.mkdir_p(File.dirname(target))
            File.rename(File.join(staging, relative), target)
          end
        end

        def remove_empty_upload_dirs(root)
          pattern = "[0-9a-z][0-9a-z]"
          (Dir.glob("#{pattern}/#{pattern}", base: root) + Dir.glob(pattern, base: root)).each do |relative|
            Dir.rmdir(File.join(root, relative))
          rescue Errno::ENOTEMPTY, Errno::EEXIST, Errno::ENOTDIR, Errno::ENOENT
            next
          end
        end
    end
  end
end
