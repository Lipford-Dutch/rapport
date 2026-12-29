require "test_helper"
require_relative "../test_helpers/cli_test_helper"

class RapportCliTokenTest < ActiveSupport::TestCase
  include CliTestHelper

  test "token create, list, and revoke work with json and text output" do
    out, err, code = run_cli("token", "create", "--user", "member@example.com", "--name", "CI Bot", "--agent", "Bot", "--read-only", "--expires", "30d", "--json")
    assert_equal 0, code, err
    created = JSON.parse(out)
    assert created["token"].start_with?("rap_")
    assert_equal "read_only", created["access_level"]
    assert_equal "Bot", created["agent_label"]
    assert created["expires_at"].present?

    out, err, code = run_cli("token", "list", "--user", "member@example.com", "--json")
    assert_equal 0, code, err
    listed = JSON.parse(out)
    entry = listed.find { |t| t["id"] == created["id"] }
    assert entry
    assert_nil entry["token"]

    out, err, code = run_cli("token", "revoke", created["id"].to_s, "--json")
    assert_equal 0, code, err
    revoked = JSON.parse(out)
    assert revoked["revoked_at"].present?
    assert_equal false, revoked["active"]
  end

  test "token commands return proper exit codes for missing user or token" do
    _out, err, code = run_cli("token", "create", "--user", "nobody@example.com", "--name", "X")
    assert_equal 3, code
    assert_match(/user not found/i, err)

    _out, err, code = run_cli("token", "revoke", "999999")
    assert_equal 3, code
    assert_match(/not found/i, err)
  end
end
