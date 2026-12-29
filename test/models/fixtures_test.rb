require "test_helper"

class FixturesTest < ActiveSupport::TestCase
  test "the stored attachment matches the fixture bytes" do
    blob = active_storage_blobs(:welcome)
    assert_equal "welcome.txt", blob.filename.to_s
    assert_equal file_fixture("welcome.txt").binread, blob.download
  end
end
