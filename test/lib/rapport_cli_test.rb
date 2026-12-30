require "test_helper"
require "open3"
require_relative "../test_helpers/cli_test_helper"

class RapportCliTest < ActiveSupport::TestCase
  BIN = Rails.root.join("bin/rapport").to_s

  include CliTestHelper

  test "version prints the version and exits 0" do
    out, err, status = Open3.capture3(BIN, "version")
    assert_equal "rapport #{Rapport::VERSION}\n", out
    assert_empty err
    assert_equal 0, status.exitstatus
  end

  test "the desktop app's copy adds the commit it was built from" do
    Dir.mktmpdir do |root|
      assert_equal Rapport::VERSION, Rapport.version_with_commit(root)
      File.write(File.join(root, "REVISION"), "1a2b3c4d5e\n")
      assert_equal "#{Rapport::VERSION} (commit 1a2b3c4)", Rapport.version_with_commit(root)
    end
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
    assert_match "user", out
    assert_match "contacts", out
    assert_match "companies", out
    assert_match "deals", out
    assert_match "tasks", out
    assert_equal 0, status.exitstatus
  end

  test "user add creates a user reading password from stdin and rejects argv password" do
    _out, err, code = run_cli(%w[user add --name Test --email t@example.com --password secret])
    assert_equal Rapport::CLI::USAGE, code
    assert_match "passwords cannot be passed as arguments", err

    out, err, code = run_cli(
      %w[user add --name Jamie --email jamie@example.com --role member],
      input: "password123\n"
    )
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_match "Created member jamie@example.com", out
    assert User.find_by!(email_address: "jamie@example.com").authenticate("password123")
  end

  test "user add returns exit 4 on validation failure" do
    _out, err, code = run_cli(
      %w[user add --name Jamie --email owner@example.com],
      input: "short\n"
    )
    assert_equal Rapport::CLI::INVALID, code
    assert_match "Email address has already been taken", err
  end

  test "user list prints users" do
    out, err, code = run_cli(%w[user list])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_match "owner@example.com", out
    assert_match "member@example.com", out
  end

  test "user passwd updates password, returns 3 on unknown user and 4 on invalid password" do
    _out, err, code = run_cli(%w[user passwd missing@example.com], input: "newpassword123\n")
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match "user not found", err

    _out, err, code = run_cli(%w[user passwd member@example.com], input: "short\n")
    assert_equal Rapport::CLI::INVALID, code
    assert_match "Password is too short", err

    out, err, code = run_cli(%w[user passwd member@example.com], input: "newpassword123\n")
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_match "Updated password", out
    assert users(:member).reload.authenticate("newpassword123")
  end

  test "contacts list and companies list output stable JSON sorted by id" do
    out, err, code = run_cli(%w[contacts list --json])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    rows = JSON.parse(out)
    assert_equal [ 201, 202 ], rows.map { |r| r["id"] }
    assert_equal File.read(Rails.root.join("test/golden/contacts_list.json")), out

    out, err, code = run_cli(%w[companies list --json])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    rows = JSON.parse(out)
    assert_equal [ 101, 102 ], rows.map { |r| r["id"] }
    assert_equal File.read(Rails.root.join("test/golden/companies_list.json")), out
  end

  test "deals list and tasks list output stable JSON sorted by id" do
    out, err, code = run_cli(%w[deals list --json])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_equal [ 301, 302, 303, 305 ], JSON.parse(out).map { |r| r["id"] }
    assert_equal File.read(Rails.root.join("test/golden/deals_list.json")), out

    out, err, code = run_cli(%w[tasks list --json])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_equal [ 401, 402, 404, 405 ], JSON.parse(out).map { |r| r["id"] }
    assert_equal File.read(Rails.root.join("test/golden/tasks_list.json")), out
  end

  test "deals list and tasks list take --all, print text, and reject bad usage" do
    out, _err, code = run_cli(%w[deals list --all])
    assert_equal Rapport::CLI::OK, code
    assert_match "304\tCedar Mill expansion", out
    assert_match "302\tHarbor spring order\tMaya Patel\twon\t$1,250.50", out

    out, _err, code = run_cli(%w[tasks list --all])
    assert_equal Rapport::CLI::OK, code
    assert_match "403\t2026-01-20\tBook the kickoff\tSam Chen\tdone", out

    _out, err, code = run_cli(%w[deals list --bogus])
    assert_equal Rapport::CLI::USAGE, code
    assert_match "invalid option", err
    _out, err, code = run_cli(%w[tasks frobnicate])
    assert_equal Rapport::CLI::USAGE, code
    assert_match "unknown tasks subcommand", err
  end

  test "pack validate, list, install, and export work via CLI" do
    out, err, code = run_cli([ "pack", "validate", Rails.root.join("packs/general").to_s ])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_match "Valid pack: general 1.5.0", out

    out, err, code = run_cli([ "pack", "validate", Rails.root.join("test/fixtures/packs/invalid_field_type").to_s ])
    assert_equal Rapport::CLI::INVALID, code
    assert_empty out
    assert_match "fields.yml: contact[0].type:", err

    out, err, code = run_cli(%w[pack list])
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_match "Installed packs:", out
    assert_match "Available packs:", out
    assert_match "general", out

    Dir.mktmpdir do |dir|
      out, err, code = run_cli([ "pack", "export", dir ])
      assert_equal Rapport::CLI::OK, code
      assert_empty err
      assert File.exist?(File.join(dir, "pack.yml"))

      _out, err, code = run_cli([ "pack", "export", dir ])
      assert_equal Rapport::CLI::ERROR, code
      assert_match "not empty", err
    end
  end
end
