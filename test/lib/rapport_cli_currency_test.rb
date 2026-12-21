require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

# bin/rapport prints amounts in the workspace currency; --json keeps numbers.
class RapportCliCurrencyTest < ActiveSupport::TestCase
  NBSP = Rapport::Money::NBSP

  def run_cli(*argv, cli: nil)
    out = StringIO.new
    cli ||= Rapport::CLI.new(out: out, err: StringIO.new, input: StringIO.new,
      env: { "RAPPORT_CONFIG" => File::NULL, "RAPPORT_USER" => "owner@example.com" })
    out = cli.out
    [ cli.run(argv), out.string ]
  end

  test "deals list, reports and today print the workspace currency locally" do
    Rapport::Money.code = "EUR"

    code, out = run_cli("deals", "list", "--all")
    assert_equal Rapport::CLI::OK, code
    assert_match "302\tHarbor spring order\tMaya Patel\twon\t1.250,50#{NBSP}€", out

    code, out = run_cli("reports", "--range", "all")
    assert_equal Rapport::CLI::OK, code
    assert_match "Open: 1 deals (4.200,00#{NBSP}€", out
    assert_no_match "$", out

    code, out = run_cli("today", "--scope", "team")
    assert_equal Rapport::CLI::OK, code
    assert_match "€)", out

    code, out = run_cli("reports", "--range", "all", "--json")
    assert_equal Rapport::CLI::OK, code
    assert_equal 4200.0, JSON.parse(out).dig("open_pipeline", "value").to_f
  end

  test "in remote mode the currency comes from the server's /api/v1/me" do
    client = Object.new
    client.define_singleton_method(:get) do |path, query: nil|
      case path
      when "/api/v1/me" then { "instance" => { "currency" => "GBP" } }
      when "/api/v1/today"
        { "scope" => "mine", "date" => "2026-12-10", "summary" => { "open_count" => 2, "open_value" => 9000.0 },
          "tasks" => [], "rotting_deals" => [] }
      end
    end
    cli = Rapport::CLI.new(out: StringIO.new, err: StringIO.new, input: StringIO.new, env: {})
    cli.define_singleton_method(:remote?) { |**| true }
    cli.define_singleton_method(:remote_client) { |**| client }
    cli.define_singleton_method(:boot_rails) { |**| raise "boot_rails must not be called in remote mode" }

    code, out = run_cli("today", cli: cli)
    assert_equal Rapport::CLI::OK, code
    assert_match "Open deals: 2 (£9,000.00)", out
  end
end
