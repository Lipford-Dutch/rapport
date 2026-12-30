require "digest"
require "fileutils"
require "rubygems/package"
require "tmpdir"
require "zlib"

module Rapport
  module Backup
    # Writes a backup archive: manifest.json first, then the database snapshot,
    # then each upload. The file appears under its name only once complete.
    class Writer
      CHUNK = 1024 * 1024

      def self.create(location, target, force: false)
        new(location, target, force: force).create
      end

      def initialize(location, target, force: false)
        @location = location
        @target = File.expand_path(target)
        @force = force
      end

      def create
        check!
        # The snapshot is staged beside the archive, not in the data directory,
        # though SQLite still needs a writable data folder for WAL shared memory.
        work_beside_target do |work|
          snapshot = File.join(work, "primary.sqlite3")
          Snapshot.copy(@location.database, snapshot)
          members = [ [ DATABASE, snapshot ], *@location.upload_files ]
          manifest = Manifest.new(
            app_version: Rapport::VERSION, schema_version: Snapshot.schema_version(snapshot),
            created_at: Time.now.utc, files: members.map { |name, path| entry_for(name, path) }
          )
          write_archive(manifest, members)
          manifest
        end
      end

      private
        def work_beside_target
          folder = File.dirname(@target)
          work = begin
            Dir.mktmpdir(".backup-", folder)
          rescue Errno::EACCES, Errno::EPERM, Errno::EROFS
            raise NotWritable, "Rapport may not write to #{folder}. Choose another place, or allow it, then try again."
          end
          yield work
        ensure
          FileUtils.remove_entry(work) if work
        end

        def check!
          raise NotFound, "no database at #{@location.database}" unless @location.database?
          raise NotFound, "no directory #{File.dirname(@target)}" unless File.directory?(File.dirname(@target))
          raise Refused, "#{@target} is a directory; give the name of a file to write" if File.directory?(@target)
          raise Refused, "#{@target} is part of the data being backed up; choose another file" if part_of_install?
          raise Refused, "#{@target} already exists; pass --force to replace it" if File.exist?(@target) && !@force
        end

        # The archive must never land on the database, a file beside it that
        # SQLite owns, or an upload: --force would replace the data with its copy.
        def part_of_install?
          databases = [ @location.database, *@location.rebuildable_databases ]
          owned = databases.flat_map { |path| [ "", "-wal", "-shm", "-journal" ].map { |suffix| path + suffix } }
          owned << @location.lock_file
          owned += @location.upload_files.map { |_name, path| path }
          target = resolved(@target)
          owned.any? { |path| target == resolved(path) }
        end

        # The real path of a file that may not exist yet: its folder is resolved
        # through any symlink, so two spellings of one place compare equal.
        def resolved(path)
          return File.realpath(path) if File.exist?(path)

          dir = File.dirname(path)
          File.join(File.directory?(dir) ? File.realpath(dir) : dir, File.basename(path))
        end

        def entry_for(name, path)
          Manifest::Entry.new(path: name, size: File.size(path), sha256: Digest::SHA256.file(path).hexdigest)
        end

        def write_archive(manifest, members)
          partial = "#{@target}.partial-#{Process.pid}"
          File.open(partial, "wb", 0o600) do |file|
            gzip = Zlib::GzipWriter.new(file, nil, nil, external_encoding: Encoding::BINARY)
            tar = Gem::Package::TarWriter.new(gzip)
            json = manifest.to_json
            tar.add_file_simple(MANIFEST, 0o644, json.bytesize) { |io| io.write(json) }
            members.each { |name, path| add_member(tar, manifest.entry(name), path) }
            tar.close
            gzip.finish
          end
          File.rename(partial, @target)
        ensure
          FileUtils.rm_f(partial) if partial && File.exist?(partial)
        end

        def add_member(tar, entry, path)
          tar.add_file_simple(entry.path, 0o644, entry.size) do |io|
            File.open(path, "rb") { |src| IO.copy_stream(src, io, entry.size) }
          end
        end
    end
  end
end
