require "test_helper"

class FixturesTest < ActiveSupport::TestCase
  test "fixtures load into the test database" do
    blob = active_storage_blobs(:welcome)
    assert_equal "welcome.txt", blob.filename.to_s
    assert_equal file_fixture("welcome.txt").size, blob.byte_size
  end
end
