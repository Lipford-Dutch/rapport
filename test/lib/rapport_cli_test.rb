require "test_helper"
require "open3"

class RapportCliTest < ActiveSupport::TestCase
  BIN = Rails.root.join("bin/rapport").to_s

  test "version prints the version and exits 0" do
    out, err, status = Open3.capture3(BIN, "version")
    assert_equal "rapport #{Rapport::VERSION}\n", out
    assert_empty err
    assert_equal 0, status.exitstatus
  end

  test "no arguments prints usage on stderr and exits 2" do
    out, err, status = Open3.capture3(BIN)
    assert_empty out
    assert_match "Usage: bin/rapport", err
    assert_equal 2, status.exitstatus
  end

  test "an unknown command prints usage on stderr and exits 2" do
    out, err, status = Open3.capture3(BIN, "nope")
    assert_empty out
    assert_match "unknown command: nope", err
    assert_match "Usage: bin/rapport", err
    assert_equal 2, status.exitstatus
  end

  test "help prints usage on stdout and exits 0" do
    out, _err, status = Open3.capture3(BIN, "help")
    assert_match "version", out
    assert_equal 0, status.exitstatus
  end
end
