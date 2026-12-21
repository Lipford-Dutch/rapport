require "test_helper"
require "stringio"
require "tmpdir"
require Rails.root.join("lib/rapport/cli")

# Local-mode command line fixes from the 2026-12-21 review: members, packs by
# name, token dates, money, empty searches, list paging, private databases.
class RapportCliLocalTest < ActiveSupport::TestCase
  def run_cli(*argv, input: "")
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new(input),
      env: { "RAPPORT_CONFIG" => File::NULL }).run(argv)
    [ out.string, err.string, code ]
  end

  test "user role, deactivate and reactivate follow the Users page's rules" do
    out, err, code = run_cli("user", "role", "member@example.com", "owner")
    assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
    assert_match "member@example.com is now an owner", out
    assert users(:member).reload.owner?

    out, _err, code = run_cli("user", "role", "member@example.com", "member")
    assert_equal Rapport::CLI::OK, code
    assert_match "is now a member", out

    _out, err, code = run_cli("user", "role", "owner@example.com", "member")
    assert_equal Rapport::CLI::INVALID, code
    assert_match "the only active owner", err
    _out, err, code = run_cli("user", "deactivate", "owner@example.com")
    assert_equal Rapport::CLI::INVALID, code
    assert_match "the only active owner", err
    assert users(:owner).reload.active?

    token = ApiToken.generate_for!(user: users(:member), name: "script")
    out, _err, code = run_cli("user", "deactivate", "member@example.com")
    assert_equal Rapport::CLI::OK, code
    assert_match "Deactivated member@example.com", out
    assert users(:member).reload.deactivated?
    assert token.reload.revoked?

    out, _err, code = run_cli("user", "reactivate", "member@example.com")
    assert_equal Rapport::CLI::OK, code
    assert users(:member).reload.active?, out

    assert_equal Rapport::CLI::NOT_FOUND, run_cli("user", "deactivate", "nobody@example.com").last
    assert_equal Rapport::CLI::USAGE, run_cli("user", "role", "member@example.com", "admin").last
  end

  test "user add makes the first account an owner and later ones members" do
    out, err, code = run_cli("user", "add", "--name", "Next", "--email", "next@example.com", input: "password123\n")
    assert_equal Rapport::CLI::OK, code, err
    assert_match "Created member next@example.com", out

    # As on a fresh install, where no account exists yet.
    User.define_singleton_method(:exists?) { |*| false }
    begin
      out, err, code = run_cli("user", "add", "--name", "First", "--email", "first@example.com", input: "password123\n")
    ensure
      User.singleton_class.remove_method(:exists?)
    end
    assert_equal Rapport::CLI::OK, code, err
    assert_match "Created owner first@example.com", out
  end

  test "pack install takes a pack's name from pack list" do
    out, err, code = run_cli("pack", "install", "general")
    assert_equal Rapport::CLI::OK, code, err
    assert_match(/\Ageneral \S+ (installed|already installed)/, out)

    _out, err, code = run_cli("pack", "install", "no-such-pack")
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match "no pack folder or available pack named no-such-pack", err
  end

  test "token create --expires takes a date and refuses a time already past" do
    out, err, code = run_cli("token", "create", "--user", "owner@example.com", "--name", "dated", "--expires", "2099-01-01", "--json")
    assert_equal Rapport::CLI::OK, code, err
    assert_equal Date.new(2099, 1, 1), Time.iso8601(JSON.parse(out)["expires_at"]).in_time_zone.to_date

    [ "2020-01-01", "2020-01-01T00:00:00Z" ].each do |past|
      _out, err, code = run_cli("token", "create", "--user", "owner@example.com", "--name", "old", "--expires", past)
      assert_equal Rapport::CLI::INVALID, code, past
      assert_match "is in the past", err
    end
    _out, err, code = run_cli("token", "create", "--user", "owner@example.com", "--name", "bad", "--expires", "2027-13-45")
    assert_equal Rapport::CLI::INVALID, code
    assert_match "invalid --expires value", err
  end

  test "today prints money as money" do
    money = Rapport::CLI::MoneyText.formatter(Rapport::CLI.new(env: { "RAPPORT_CONFIG" => File::NULL }))
    assert_equal "$1,452,990.00", money.(1452990.0)
    assert_equal "$0.00", money.(nil)
    assert_equal "-$12.50", money.("-12.5")
    out, err, code = run_cli("today", "--as", "owner@example.com")
    assert_equal Rapport::CLI::OK, code, err
    assert_match(/Open deals: \d+ \(\$[\d,]+\.\d\d\)/, out)
  end

  test "an empty search is a usage error" do
    [ "", "   " ].each do |query|
      _out, err, code = run_cli("search", query)
      assert_equal Rapport::CLI::USAGE, code
      assert_match "the query is empty", err
    end
  end

  test "a local list that stopped at its limit says so, --all pages through every record, and a bad limit is refused" do
    out, err, code = run_cli("contacts", "list", "--limit", "1")
    assert_equal Rapport::CLI::OK, code
    assert_equal 1, out.lines.size
    assert_match "note: there are more; run again with --offset 1 for the next 1, or --all for every record", err

    out, err, code = run_cli("contacts", "list", "--all", "--limit", "1", "--json")
    assert_equal Rapport::CLI::OK, code, err
    assert_equal Contact.count, JSON.parse(out).size
    assert_operator Contact.count, :>=, 2
    assert_empty err

    [ "0", "201" ].each do |limit|
      _out, err, code = run_cli("contacts", "list", "--limit", limit)
      assert_equal Rapport::CLI::USAGE, code
      assert_match "--limit must be between 1 and 200", err
    end
    assert_equal Rapport::Records::MAX_LIMIT, Rapport::CLI::ListRunner::MAX_LIMIT
  end

  test "a database file the app creates is readable by its owner only" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "fresh.sqlite3")
      old_umask = File.umask(0o022)
      begin
        adapter = ActiveRecord::ConnectionAdapters::SQLite3Adapter.new(adapter: "sqlite3", database: path)
        adapter.execute("CREATE TABLE t (id INTEGER PRIMARY KEY)")
      ensure
        adapter&.disconnect!
        File.umask(old_umask)
      end
      Dir.glob("#{path}*").each { |file| assert_equal 0o600, File.stat(file).mode & 0o777, file }
    end
  end
end
