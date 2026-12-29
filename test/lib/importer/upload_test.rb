require "test_helper"

class Rapport::Importer::UploadTest < ActiveSupport::TestCase
  Upload = Rapport::Importer::Upload

  test "a sweep continues when another sweep removes an upload before the timestamp read" do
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

    # Only the first sweep uses these Pathname objects. The second reads the
    # same directory from disk, with a cutoff that removes only the oldest.
    first = Class.new(Upload)
    first.define_singleton_method(:root) { root }
    root.define_singleton_method(:children) { [ oldest, expired, fresh ] }
    oldest.define_singleton_method(:mtime) do
      Upload.sweep(now: now - 36.hours)
      super()
    end

    first.sweep(now: now)
    assert_not oldest.exist?
    assert_not expired.exist?
    assert fresh.join("data.csv").file?
  ensure
    FileUtils.rm_rf([ oldest, expired, fresh ].compact)
  end
end
