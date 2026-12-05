require "test_helper"
require_relative "backup_test_helper"

# Every damaged or hostile archive is refused before anything is touched.
class BackupTamperTest < ActiveSupport::TestCase
  include BackupTestHelper

  setup do
    setup_install
    @archive = backup
    @members = read_archive(@archive)
    with_db { |db| db.execute("UPDATE notes SET body = 'current' WHERE id = 1") }
    @before = data_state
  end
  teardown { teardown_install }

  def assert_refused(archive, message)
    database = FakeDatabase.new
    error = assert_raises(Rapport::Backup::Invalid) { restore(archive, force: true, database: database) }
    assert_match message, error.message
    assert_equal @before, data_state, "the data directory is unchanged"
    assert_empty database.calls
  end

  def tampered(members)
    write_archive(File.join(@dir, "tampered-#{SecureRandom.hex(4)}.tar.gz"), members)
  end

  test "a changed byte in the compressed file" do
    bytes = File.binread(@archive)
    bytes.setbyte(bytes.bytesize / 2, bytes.getbyte(bytes.bytesize / 2) ^ 0xff)
    File.binwrite(@archive, bytes)
    assert_refused @archive, /not an intact|not a valid|checksum|cannot be read|damaged|unexpected/
  end

  test "a changed byte inside the database member" do
    members = @members.map do |name, bytes|
      next [ name, bytes ] unless name == "db/primary.sqlite3"

      changed = bytes.dup
      changed.setbyte(changed.bytesize - 10, changed.getbyte(changed.bytesize - 10) ^ 0x01)
      [ name, changed ]
    end
    assert_refused tampered(members), "db/primary.sqlite3 does not match its checksum"
  end

  test "a member reaching outside with ../" do
    assert_refused tampered(@members + [ [ "uploads/../../evil", "x" ] ]), "reaches outside the archive"
  end

  test "an absolute member path" do
    assert_refused tampered(@members + [ [ "/tmp/evil", "x" ] ]), /absolute path|unexpected member/
  end

  test "a symlink member" do
    assert_refused tampered(@members + [ [ "uploads/ab/cd/abcdlink", :symlink, "/etc/passwd" ] ]), "is a symlink"
  end

  test "an extra member not in the manifest" do
    assert_refused tampered(@members + [ [ "uploads/ef/gh/efgh0000", "x" ] ]), "not in the manifest"
  end

  test "an unexpected member name" do
    assert_refused tampered(@members + [ [ "config/master.key", "x" ] ]), "unexpected member config/master.key"
  end

  test "a member listed in the manifest but missing" do
    assert_refused tampered(@members.reject { |name, _| name.start_with?("uploads/") }), "missing uploads/"
  end

  test "a member listed twice" do
    assert_refused tampered(@members + [ @members.last ]), "appears twice"
  end

  test "the manifest not first, or not a manifest" do
    assert_refused tampered(@members.rotate), "expected manifest.json"
    assert_refused tampered([ [ "manifest.json", "{" ], *@members.drop(1) ]), "manifest.json cannot be read"
  end

  test "a manifest naming a different schema than the database" do
    manifest = JSON.parse(@members.first.last)
    manifest["schema_version"] = SCHEMA_VERSION - 1
    assert_refused tampered([ [ "manifest.json", JSON.generate(manifest) ], *@members.drop(1) ]), "differs from the manifest"
  end

  test "data appended after the end of the archive" do
    File.open(@archive, "ab") { |f| f.write(Zlib.gzip("more")) }
    assert_refused @archive, /after its end|not an intact/
  end

  test "an AppleDouble member from macOS tar is refused with a COPYFILE_DISABLE hint" do
    assert_refused tampered([ [ "._manifest.json", "x" ], *@members ]), /AppleDouble.*COPYFILE_DISABLE=1 tar/
  end

  test "a file that is not gzip at all" do
    File.write(@archive, "just text")
    assert_refused @archive, "not an intact .tar.gz"
  end
end
