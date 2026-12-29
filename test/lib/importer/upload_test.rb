require "test_helper"

class Rapport::Importer::UploadTest < ActiveSupport::TestCase
  Upload = Rapport::Importer::Upload

  test "a sweep continues when another request removes an upload before the timestamp read" do
    now = Time.current
    root = Upload.root
    oldest, expired, fresh = [ 3.days, 2.days, 1.hour ].map do |age|
      dir = root.join(SecureRandom.hex(16))
      FileUtils.mkdir_p(dir)
      File.write(dir.join("data.csv"), "Name\nExample\n")
      timestamp = (now - age).to_time
      File.utime(timestamp, timestamp, dir)
      dir
    end

    # Only this sweep uses these Pathname objects. Reading the oldest one's
    # timestamp first removes it, as someone cancelling that import would.
    first = Class.new(Upload)
    first.define_singleton_method(:root) { root }
    root.define_singleton_method(:children) { [ oldest, expired, fresh ] }
    oldest.define_singleton_method(:mtime) do
      FileUtils.rm_rf(to_s)
      super()
    end

    first.sweep(now: now)
    assert_not oldest.exist?
    assert_not expired.exist?
    assert fresh.join("data.csv").file?
  ensure
    FileUtils.rm_rf([ oldest, expired, fresh ].compact)
  end

  test "a sweep leaves an upload being imported alone, however old it is" do
    token = store_upload.token
    Upload.hold(token) do |upload|
      claimed = upload.claim
      expire(claimed.dir)
      Upload.sweep
      assert_equal "Example", claimed.csv.rows.first["Name"]
      assert_equal "contacts.csv", claimed.filename
      claimed.destroy
    end
    assert_not Upload.root.join("#{token}.claimed").exist?
  end

  test "an abandoned upload goes with the first sweep after an import ends" do
    abandoned = store_upload.dir
    in_use = store_upload.token
    expire(abandoned)
    Upload.hold(in_use) do
      Upload.sweep
      assert abandoned.exist?
    end
    Upload.sweep
    assert_not abandoned.exist?
  end

  test "a sweep removes a claimed upload whose import died" do
    claimed = nil
    Upload.hold(store_upload.token) { |upload| claimed = upload.claim }
    Upload.sweep
    assert claimed.dir.exist?, "it is less than a day old"

    expire(claimed.dir)
    Upload.sweep
    assert_not claimed.dir.exist?
  end

  test "a sweep removes an expired folder that has no CSV" do
    dir = Upload.root.join(SecureRandom.hex(16))
    FileUtils.mkdir_p(dir)
    expire(dir)
    Upload.sweep
    assert_not dir.exist?
  end

  test "holding an upload that is gone yields nil" do
    upload = store_upload
    upload.destroy
    assert_equal [ nil, nil ], [ upload.token, nil ].map { |token| Upload.hold(token) { |held| held } }
  end

  test "a sweep that cannot use the lock removes nothing, says so once and does not raise" do
    dir = store_upload.dir
    expire(dir)
    log = StringIO.new
    logger, Rails.logger = Rails.logger, ActiveSupport::Logger.new(log)
    Upload.instance_variable_set(:@sweep_warned, nil)
    without_import_locks { 2.times { Upload.sweep } }
    assert dir.exist?
    assert_equal 1, log.string.scan("Old import uploads in #{Upload.root} are not being removed").size, log.string

    Upload.sweep
    assert_not dir.exist?, "swept once the lock works"
  ensure
    Rails.logger = logger
  end

  private
    def store_upload
      Upload.store(StringIO.new("Name\nExample\n"), record_type: "Company", filename: "contacts.csv")
    end

    def expire(dir)
      old = 2.days.ago.to_time
      File.utime(old, old, dir)
    end
end
