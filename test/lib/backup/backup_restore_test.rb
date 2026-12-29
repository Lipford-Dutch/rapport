require "test_helper"
require_relative "backup_test_helper"

class BackupRestoreTest < ActiveSupport::TestCase
  include BackupTestHelper

  setup { setup_install }
  teardown { teardown_install }

  test "a backup holds the manifest first, the database snapshot and each upload" do
    archive = backup
    members = read_archive(archive).to_h
    upload_names = UPLOAD_KEYS.map { |k| "uploads/#{k[0, 2]}/#{k[2, 2]}/#{k}" }
    assert_equal [ "manifest.json", "db/primary.sqlite3", *upload_names.sort ], read_archive(archive).map(&:first)

    manifest = Rapport::Backup::Manifest.parse(members["manifest.json"])
    assert_equal [ Rapport::VERSION, SCHEMA_VERSION ], [ manifest.app_version, manifest.schema_version ]
    members.except("manifest.json").each do |name, bytes|
      assert_equal Digest::SHA256.hexdigest(bytes), manifest.entry(name).sha256, name
    end
    refute members.keys.any? { |name| name.include?("cache") }, "rebuildable databases are left out"
    assert_equal 0o600, File.stat(archive).mode & 0o777
  end

  test "backup refuses to replace a file without force and names a missing database" do
    archive = backup
    assert_raises(Rapport::Backup::Refused) { Rapport::Backup::Writer.create(@location, archive) }
    Rapport::Backup::Writer.create(@location, archive, force: true)

    File.delete(@location.database)
    assert_raises(Rapport::Backup::NotFound) { backup("other.tar.gz") }
  end

  test "restore without force is refused and changes nothing" do
    archive = backup
    with_db { |db| db.execute("UPDATE notes SET body = 'edited' WHERE id = 1") }
    before = data_state
    database = FakeDatabase.new

    error = assert_raises(Rapport::Backup::Refused) { restore(archive, database: database) }
    assert_match "pass --force", error.message
    assert_equal before, data_state
    assert_empty database.calls
  end

  test "restore with force brings back the earlier data after a safety copy that itself restores" do
    archive = backup
    with_db { |db| db.execute_batch("UPDATE notes SET body = 'edited' WHERE id = 1; INSERT INTO notes (body) VALUES ('third')") }
    added = write_upload("zz99newupload0000000000000000", "added later")
    database = FakeDatabase.new

    result = restore(archive, force: true, database: database)

    assert_equal %w[first second], notes
    refute File.exist?(added), "an upload added after the backup is gone"
    UPLOAD_KEYS.each { |key| assert File.file?(File.join(@data, key[0, 2], key[2, 2], key)) }
    refute File.exist?(File.join(@data, "production_cache.sqlite3")), "rebuildable databases are removed"
    assert_equal %i[disconnect prepare], database.calls
    assert_match %r{/pre-restore-\d{8}-\d{6}\.tar\.gz\z}, result.safety_copy
    assert_equal File.dirname(@location.database), File.dirname(result.safety_copy)
    assert_empty Dir.glob(".restore-*", base: @data), "the staging folder is removed"

    restore(result.safety_copy, force: true)
    assert_equal %w[edited second third], notes
    assert File.file?(added)
  end

  test "restore into an empty data directory needs no force and writes no safety copy" do
    archive = backup
    FileUtils.rm_rf(Dir.glob("#{@data}/*"))
    result = restore(archive)
    assert_nil result.safety_copy
    assert_equal %w[first second], notes
  end

  test "a missing archive, a newer schema and a running server are refused" do
    assert_raises(Rapport::Backup::NotFound) { restore(File.join(@dir, "nope.tar.gz"), force: true) }

    archive = backup
    error = assert_raises(Rapport::Backup::Refused) { restore(archive, force: true, app_schema_version: SCHEMA_VERSION - 1) }
    assert_match "newer than this app's", error.message

    File.open(@location.lock_file, File::RDWR | File::CREAT, 0o600) do |lock|
      assert lock.flock(File::LOCK_EX | File::LOCK_NB)
      error = assert_raises(Rapport::Backup::Refused) { restore(archive) }
      assert_match @location.data_dir, error.message
      assert_match "stop it first", error.message
      before = data_state
      error = assert_raises(Rapport::Backup::Refused) { restore(archive, force: true) }
      assert_match "stop it first", error.message
      assert_equal before, data_state, "force does not override a running server"

      # backup still works while the server holds the lock and never includes server.lock
      live_archive = backup("while-locked.tar.gz")
      refute read_archive(live_archive).map(&:first).any? { |name| name.include?("server.lock") }
    end

    refute @location.server_running?, "releasing the lock clears the running-server state"
  end

  test "a backup taken while another connection holds a write transaction is consistent" do
    writer = SQLite3::Database.new(@location.database)
    writer.busy_timeout = 1000
    begin
      writer.execute("BEGIN IMMEDIATE")
      500.times { |i| writer.execute("INSERT INTO notes (body) VALUES (?)", [ "pending #{i}" ]) }
      writer.execute("UPDATE notes SET body = 'half-written' WHERE id = 1")
      archive = backup
    ensure
      writer.execute("COMMIT")
      writer.close
    end

    Dir.mktmpdir do |out|
      Rapport::Backup::Reader.extract(archive, out)
      snapshot = File.join(out, "db/primary.sqlite3")
      with_db(snapshot) { |db| assert_equal "ok", db.get_first_value("PRAGMA integrity_check") }
      assert_equal %w[first second], notes(snapshot)
    end
    assert_equal 502, notes.size, "the writer's transaction still committed"
  end

  test "backup refuses a target that is the database, a file SQLite keeps beside it, or an upload" do
    upload = @location.upload_files.first.last
    link = File.join(@dir, "link.tar.gz")
    File.symlink(@location.database, link)
    before = data_state

    [ @location.database, "#{@location.database}-wal", @location.rebuildable_databases.first, upload, link ].each do |target|
      error = assert_raises(Rapport::Backup::Refused, target) { Rapport::Backup::Writer.create(@location, target, force: true) }
      assert_match "part of the data being backed up", error.message
    end
    assert_equal before, data_state
    assert_equal %w[first second], notes
  end

  test "backup refuses a directory as its target" do
    error = assert_raises(Rapport::Backup::Refused) { Rapport::Backup::Writer.create(@location, @dir, force: true) }
    assert_match "is a directory", error.message
  end

  test "backup stages its snapshot beside the archive and leaves the data directory alone" do
    before = Dir.children(@data).sort
    seen = nil
    original = Rapport::Backup::Snapshot.method(:copy)
    Rapport::Backup::Snapshot.define_singleton_method(:copy) do |source, target|
      seen = target
      original.call(source, target)
    end
    backup
    assert seen.start_with?(@dir + "/.backup-"), seen
    assert_equal before, Dir.children(@data).sort - %w[production.sqlite3-shm production.sqlite3-wal] | before
    assert_empty Dir.glob(File.join(@dir, ".backup-*"))
  ensure
    Rapport::Backup::Snapshot.define_singleton_method(:copy, original) if original
  end

  test "backup of a damaged database is refused with a sentence" do
    File.write(@location.database, "NOT A SQLITE DB")
    error = assert_raises(Rapport::Backup::Invalid) { backup("damaged.tar.gz") }
    assert_match "is damaged", error.message
    assert_not File.exist?(File.join(@dir, "damaged.tar.gz"))
  end

  test "restore with force over a damaged database keeps a raw copy and restores" do
    archive = backup
    File.write(@location.database, "NOT A SQLITE DB")

    result = restore(archive, force: true)

    assert_equal %w[first second], notes
    assert File.directory?(result.safety_copy), result.safety_copy
    assert_match(/pre-restore-\d{8}-\d{6}-damaged\z/, result.safety_copy)
    assert_equal "NOT A SQLITE DB", File.read(File.join(result.safety_copy, "production.sqlite3"))
    key = UPLOAD_KEYS.first
    assert_equal "bytes of #{key}", File.read(File.join(result.safety_copy, "uploads", key[0, 2], key[2, 2], key))
  end

  test "a lock on another data folder does not block restore here" do
    archive = backup
    other_data = File.join(@dir, "other_data")
    FileUtils.mkdir_p(other_data)
    File.open(Rapport::ServerLock.path(other_data), File::RDWR | File::CREAT, 0o600) do |lock|
      assert lock.flock(File::LOCK_EX | File::LOCK_NB)
      result = restore(archive, force: true)
      assert result.manifest
    end
  end

  test "restore into a folder with a schema-less sqlite file needs no force and writes no damaged copy" do
    archive = backup
    FileUtils.rm_rf(Dir.glob("#{@data}/*"))
    # Create a valid SQLite file with no tables (what opening a missing DB leaves behind).
    db = SQLite3::Database.new(@location.database)
    db.execute("PRAGMA journal_mode = WAL")
    db.close
    assert File.size(@location.database).positive?

    result = restore(archive)
    assert_nil result.safety_copy
    assert_empty Dir.glob("pre-restore-*", base: @data)
    assert_equal %w[first second], notes
  end

  test "backup of a read-only data folder reports that the folder is read-only" do
    File.chmod(0o555, @data)
    error = assert_raises(Rapport::Backup::Refused) { backup("ro.tar.gz") }
    assert_match "is read-only", error.message
    assert_no_match(/cannot be read/, error.message)
  ensure
    File.chmod(0o755, @data) if File.directory?(@data)
  end

  test "a target beside the database is recognised through a symlinked data directory" do
    link = File.join(@dir, "data-link")
    File.symlink(@data, link)
    wal = File.join(link, "production.sqlite3-journal")
    assert_not File.exist?(wal)

    error = assert_raises(Rapport::Backup::Refused) { Rapport::Backup::Writer.create(@location, wal) }
    assert_match "part of the data being backed up", error.message
    assert Rapport::Backup::Writer.create(@location, File.join(link, "ok.tar.gz")), "another file in the data directory is fine"
  end

  test "restore holds the server lock while it replaces the data, and a server cannot take it meanwhile" do
    archive = backup
    seen = {}
    database = FakeDatabase.new
    data_dir = @location.data_dir
    database.define_singleton_method(:prepare) do
      seen[:held] = Rapport::ServerLock.held?(data_dir)
      warnings = StringIO.new
      seen[:server] = Rapport::ServerLock.acquire!(data_dir, warn_to: warnings)
      seen[:warning] = warnings.string
      super()
    end

    assert restore(archive, force: true, database: database)
    assert_equal true, seen[:held]
    assert_nil seen[:server]
    assert_match "held by a restore in progress", seen[:warning]
    assert_not @location.server_running?, "the lock is released when the restore ends"
  end

  test "one lock for a data folder however it is spelled, and a folder that cannot hold a lock is not an error" do
    link = File.join(@dir, "data-link")
    File.symlink(@data, link)
    assert_equal Rapport::ServerLock.path(@data), Rapport::ServerLock.path(link)

    File.open(Rapport::ServerLock.path(link), File::RDWR | File::CREAT, 0o600) do |lock|
      assert lock.flock(File::LOCK_EX | File::LOCK_NB)
      assert @location.server_running?, "a server started on the symlinked spelling is seen"
    end

    not_a_folder = File.join(@dir, "plain-file")
    File.write(not_a_folder, "x")
    warnings = StringIO.new
    assert_nil Rapport::ServerLock.acquire!(File.join(not_a_folder, "data"), warn_to: warnings)
    assert_match(/\Arapport: no server lock in /, warnings.string)
    assert_equal [ :ran ], Rapport::ServerLock.exclusively(File.join(not_a_folder, "data")) { :ran }
  end

  # Link v1 SPEC §6.3: a restore pauses every connection not revoked (and
  # outbound webhooks) before the app serves a request, unless the owner
  # passed --keep-connections for a genuine disaster recovery.
  test "restore pauses every connection not revoked, and --keep-connections leaves them" do
    with_db do |db|
      db.execute_batch(<<~SQL)
        CREATE TABLE webhooks (id INTEGER PRIMARY KEY, active BOOLEAN);
        INSERT INTO webhooks (active) VALUES (1);
        CREATE TABLE link_connections (id INTEGER PRIMARY KEY, status TEXT, status_reason TEXT, paused_at DATETIME, updated_at DATETIME);
        INSERT INTO link_connections (status, status_reason) VALUES ('active', NULL), ('paused', 'owner'), ('revoked', 'owner');
      SQL
    end
    archive = backup

    restore(archive, force: true)
    rows = with_db { |db| db.execute("SELECT status, status_reason, paused_at IS NOT NULL FROM link_connections ORDER BY id") }
    assert_equal [ [ "paused", "restore", 1 ], [ "paused", "restore", 1 ], [ "revoked", "owner", 0 ] ], rows
    assert_equal [ [ 0 ] ], with_db { |db| db.execute("SELECT active FROM webhooks") }

    Rapport::Backup::Restorer.restore(@location, archive, force: true, keep_connections: true,
      database: FakeDatabase.new, app_schema_version: SCHEMA_VERSION)
    rows = with_db { |db| db.execute("SELECT status FROM link_connections ORDER BY id") }
    assert_equal [ [ "active" ], [ "paused" ], [ "revoked" ] ], rows
  end

  test "restores of one archive end every session and never repeat a session id, whatever the clock says" do
    create_sessions(2)
    archive = backup
    seen = [ 1, 2 ] + Array.new(8) { next_session_id }

    freeze_time do
      [ false, true, false ].each do |keep_connections|
        Rapport::Backup::Restorer.restore(@location, archive, force: true, keep_connections: keep_connections,
          database: FakeDatabase.new, app_schema_version: SCHEMA_VERSION)
        assert_equal 0, session_count
        seen.concat(Array.new(8) { next_session_id })
        FileUtils.rm(Dir.glob("#{@data}/pre-restore-*")) # named by the second, and the clock is stopped
      end

      # A backup of a restored install, restored twice more, once as on a new
      # machine that knows nothing of the ids given out before.
      later = backup("later.tar.gz")
      2.times do
        seen.concat(Array.new(8) { next_session_id })
        FileUtils.rm_rf(Dir.glob("#{@data}/*"))
        restore(later)
        assert_equal 0, session_count
        seen.concat(Array.new(8) { next_session_id })
      end
    end
    assert_equal seen.uniq, seen
  end

  test "a restore that fails after the swap leaves no session and no session id to repeat" do
    create_sessions(1)
    archive = backup
    seen = [ 1, next_session_id ]
    database = FakeDatabase.new
    database.define_singleton_method(:prepare) { raise "search rebuild failed" }

    assert_raises(RuntimeError) { restore(archive, force: true, database: database) }
    assert_equal 0, session_count
    assert_not_includes seen, next_session_id
  end

  # Rails rebuilds a SQLite table to alter it, which resets its id counter. A
  # migration that alters sessions would undo what the restore did before it.
  # AddSecretDigestToSessions does not: test/migrations checks that.
  test "no migration rebuilds the sessions table" do
    touching = Rails.root.glob("db/migrate/*.rb").select { |file| file.read.match?(/\bsessions\b/) }
    assert_equal %w[20261203233657_create_sessions.rb 20261229210000_add_secret_digest_to_sessions.rb],
      touching.map { |file| file.basename.to_s }.sort,
      "set the session id counter again after this migration, see Restorer#end_sessions"
  end

  private
    def create_sessions(count)
      with_db { |db| db.execute("CREATE TABLE sessions (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER)") }
      count.times { next_session_id }
    end

    def next_session_id
      with_db do |db|
        db.execute("INSERT INTO sessions (user_id) VALUES (9)")
        db.last_insert_row_id
      end
    end

    def session_count
      with_db { |db| db.get_first_value("SELECT COUNT(*) FROM sessions") }
    end
end
