require "digest"
require "rubygems/package"
require "sqlite3"
require "tmpdir"
require "zlib"

# A throwaway install for backup tests: a SQLite file with schema_migrations
# and a notes table, a few Active Storage-style upload files, no Rails pool.
module BackupTestHelper
  SCHEMA_VERSION = 20261201000000
  UPLOAD_KEYS = %w[abcd1234efgh5678ijkl9012mnop qrst3456uvwx7890yzab1234cdef].freeze

  class FakeDatabase
    attr_reader :calls

    def initialize
      @calls = []
    end

    def disconnect = @calls << :disconnect
    def prepare = @calls << :prepare
  end

  def setup_install
    @dir = Dir.mktmpdir("rapport-backup-test")
    @data = File.join(@dir, "data")
    FileUtils.mkdir_p(@data)
    @location = Rapport::Backup::Location.new(
      database: File.join(@data, "production.sqlite3"),
      uploads_root: @data,
      rebuildable_databases: [ File.join(@data, "production_cache.sqlite3") ]
    )
    with_db do |db|
      db.execute("PRAGMA journal_mode = WAL")
      db.execute("CREATE TABLE schema_migrations (version varchar NOT NULL PRIMARY KEY)")
      db.execute("INSERT INTO schema_migrations VALUES ('20261101000000'), ('#{SCHEMA_VERSION}')")
      db.execute("CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT)")
      db.execute("INSERT INTO notes (body) VALUES ('first'), ('second')")
    end
    UPLOAD_KEYS.each { |key| write_upload(key, "bytes of #{key}") }
    File.write(File.join(@data, "production_cache.sqlite3"), "cache")
  end

  def teardown_install
    FileUtils.rm_rf(@dir) if @dir
  end

  def with_db(path = @location.database)
    db = SQLite3::Database.new(path)
    yield db
  ensure
    db&.close
  end

  def notes(path = @location.database)
    with_db(path) { |db| db.execute("SELECT body FROM notes ORDER BY id").flatten }
  end

  def write_upload(key, content)
    path = File.join(@data, key[0, 2], key[2, 2], key)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    path
  end

  def backup(name = "backup.tar.gz")
    path = File.join(@dir, name)
    Rapport::Backup::Writer.create(@location, path)
    path
  end

  def restore(archive, force: false, database: FakeDatabase.new, app_schema_version: SCHEMA_VERSION)
    Rapport::Backup::Restorer.restore(@location, archive, force: force, database: database, app_schema_version: app_schema_version)
  end

  # Everything under the data directory with its digest, to show nothing moved.
  # The lock file is not data: a restore creates it, empty, to take the lock.
  def data_state
    (Dir.glob("**/*", File::FNM_DOTMATCH, base: @data).sort - [ Rapport::ServerLock::FILENAME ]).filter_map do |relative|
      path = File.join(@data, relative)
      [ relative, Digest::SHA256.file(path).hexdigest ] if File.file?(path)
    end
  end

  # Members as [name, bytes] or [name, :symlink, target]; writes a .tar.gz.
  def write_archive(path, members)
    File.open(path, "wb") do |file|
      gzip = Zlib::GzipWriter.new(file)
      tar = Gem::Package::TarWriter.new(gzip)
      members.each do |name, bytes, target|
        if bytes == :symlink
          tar.add_symlink(name, target, 0o777)
        else
          tar.add_file_simple(name, 0o644, bytes.bytesize) { |io| io.write(bytes) }
        end
      end
      tar.close
      gzip.finish
    end
    path
  end

  def read_archive(path)
    Zlib::GzipReader.open(path) do |gzip|
      Gem::Package::TarReader.new(gzip).map { |entry| [ entry.full_name, entry.read.to_s.b ] }
    end
  end
end
