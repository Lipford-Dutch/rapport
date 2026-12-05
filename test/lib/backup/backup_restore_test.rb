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

    File.write(@location.pid_file, Process.pid.to_s)
    error = assert_raises(Rapport::Backup::Refused) { restore(archive) }
    assert_match "server is running (pid #{Process.pid}", error.message
    before = data_state
    error = assert_raises(Rapport::Backup::Refused) { restore(archive, force: true) }
    assert_match "stop it first", error.message
    assert_equal before, data_state, "force does not override a running server"

    File.write(@location.pid_file, "999999999")
    assert_nil @location.running_server_pid, "a stale pid file is ignored"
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

  test "the running-server refusal says what to do about a pid file left by a crash" do
    archive = backup
    File.write(@location.pid_file, Process.pid.to_s)
    error = assert_raises(Rapport::Backup::Refused) { restore(archive, force: true) }
    assert_match "left over from a crash: delete it", error.message
    assert_match @location.pid_file, error.message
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
end
