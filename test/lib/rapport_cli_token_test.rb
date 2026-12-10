require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

class RapportCliTokenTest < ActiveSupport::TestCase
  def run_cli(*argv)
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err).run(argv)
    [ code, out.string, err.string ]
  end

  test "token create, list, and revoke work with json and text output" do
    code, out, err = run_cli("token", "create", "--user", "member@example.com", "--name", "CI Bot", "--agent", "Bot", "--read-only", "--expires", "30d", "--json")
    assert_equal 0, code, err
    created = JSON.parse(out)
    assert created["token"].start_with?("rap_")
    assert_equal "read_only", created["access_level"]
    assert_equal "Bot", created["agent_label"]
    assert created["expires_at"].present?

    code, out, err = run_cli("token", "list", "--user", "member@example.com", "--json")
    assert_equal 0, code, err
    listed = JSON.parse(out)
    entry = listed.find { |t| t["id"] == created["id"] }
    assert entry
    assert_nil entry["token"]

    code, out, err = run_cli("token", "revoke", created["id"].to_s, "--json")
    assert_equal 0, code, err
    revoked = JSON.parse(out)
    assert revoked["revoked_at"].present?
    assert_equal false, revoked["active"]
  end

  test "token commands return proper exit codes for missing user or token" do
    code, _out, err = run_cli("token", "create", "--user", "nobody@example.com", "--name", "X")
    assert_equal 3, code
    assert_match(/user not found/i, err)

    code, _out, err = run_cli("token", "revoke", "999999")
    assert_equal 3, code
    assert_match(/not found/i, err)
  end
end
