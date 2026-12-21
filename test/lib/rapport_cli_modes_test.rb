require "test_helper"
require "tmpdir"
require_relative "cli_mock_api"

# Local and remote mode (decision 13): what refuses after a login, what
# RAPPORT_URL alone means, and what `login` accepts as a rapport server.
class RapportCliModesTest < ActiveSupport::TestCase
  include CliMockApi

  LOCAL_ONLY = [
    %w[import contacts x.csv], %w[export contacts], %w[backup x.tar.gz], %w[restore x.tar.gz],
    %w[pack list], %w[user list], %w[token list], %w[mcp]
  ].freeze

  def remote_env(dir, url: "https://crm.example.com")
    path = File.join(dir, "config.toml")
    Rapport::CLI::Config.new(path: path).save_profile("default", url: url, token: "rap_saved")
    { "RAPPORT_CONFIG" => path }
  end

  test "after login every local-only command refuses with a usage error naming the way out" do
    Dir.mktmpdir do |dir|
      env = remote_env(dir)
      LOCAL_ONLY.each do |argv|
        code, out, err = run_cli(*argv, env: env)
        assert_equal Rapport::CLI::USAGE, code, argv.join(" ")
        assert_empty out
        assert_match "#{argv.first} works on the local data folder", err
        assert_match "https://crm.example.com (saved profile \"default\")", err
        assert_match "RAPPORT_LOCAL=1", err
        assert_match "bin/rapport logout", err
      end

      code, _out, err = run_cli("export", "contacts", env: { "RAPPORT_URL" => "https://crm.example.com", "RAPPORT_TOKEN" => "rap_x", "RAPPORT_CONFIG" => File::NULL })
      assert_equal Rapport::CLI::USAGE, code
      assert_match "(RAPPORT_URL)", err
      assert_match "unset RAPPORT_URL", err
    end
  end

  test "RAPPORT_LOCAL=1 runs a local-only command on the local data folder and says which" do
    Dir.mktmpdir do |dir|
      env = remote_env(dir).merge("RAPPORT_LOCAL" => "1")
      code, out, err = run_cli("user", "list", env: env)
      assert_equal Rapport::CLI::OK, code, err
      assert_match "rapport: using the local data folder #{Rapport::DataDir.path}", err
      assert_match "owner@example.com", out
    end
  end

  test "RAPPORT_URL without a token or a saved login is local mode, as in Docker" do
    env = { "RAPPORT_URL" => "https://crm.example.com", "RAPPORT_CONFIG" => File::NULL }
    cli = Rapport::CLI.new(out: StringIO.new, err: StringIO.new, env: env)
    assert_not cli.remote?
    code, out, err = run_cli("contacts", "list", env: env)
    assert_equal Rapport::CLI::OK, code, err
    assert_match "Jordan", out
    code, _out, err = run_cli("user", "list", env: env)
    assert_equal Rapport::CLI::OK, code, err
  end

  test "merge and erase refusals name RAPPORT_LOCAL=1 and logout for a saved login" do
    Dir.mktmpdir do |dir|
      env = remote_env(dir)
      code, _out, err = run_cli("contacts", "merge", "1", "--into", "2", env: env)
      assert_equal Rapport::CLI::USAGE, code
      assert_match "merge runs only against the local data folder", err
      assert_match "RAPPORT_LOCAL=1", err
      assert_match "bin/rapport logout", err
      code, _out, err = run_cli("deals", "erase", "1", "--confirm", "DELETE x", env: env)
      assert_equal Rapport::CLI::USAGE, code
      assert_match "erase runs only against the local data folder", err
      assert_match "bin/rapport logout", err
    end
  end

  test "login saves nothing unless the server answers as rapport, warns on plain http, and writes a 0600 file" do
    Dir.mktmpdir do |dir|
      config = File.join(dir, "rapport", "config.toml")
      env = { "RAPPORT_CONFIG" => config }
      not_rapport = ->(_m, _p, _h, _b) { [ 200, "<html><body>Welcome to nginx</body></html>", "text/html" ] }
      with_mock_api_server(not_rapport) do |url|
        code, _out, err = run_cli("login", "--url", url, "--token", "rap_x", env: env)
        assert_equal Rapport::CLI::ERROR, code
        assert_match "is it a rapport server", err
      end
      other_json = ->(_m, _p, _h, _b) { [ 200, { ok: true } ] }
      with_mock_api_server(other_json) do |url|
        code, _out, err = run_cli("login", "--url", url, "--token", "rap_x", env: env)
        assert_equal Rapport::CLI::ERROR, code
        assert_match "not as a rapport server", err
        assert_match "nothing was saved", err
      end
      assert_not File.exist?(config), "nothing saved"

      rapport = ->(_m, _p, _h, _b) { [ 200, { user: { name: "O", email_address: "o@example.com" }, token: {} } ] }
      with_mock_api_server(rapport) do |url|
        old_umask = File.umask(0o022)
        code, _out, err = run_cli("login", "--url", url, "--token", "rap_x", env: env)
        File.umask(old_umask)
        assert_equal Rapport::CLI::OK, code, err
        assert_no_match(/warning/, err, "127.0.0.1 is this computer")
      end
      assert_equal 0o600, File.stat(config).mode & 0o777
      assert_equal 0o700, File.stat(File.dirname(config)).mode & 0o777
      assert_empty Dir.glob("#{File.dirname(config)}/*.tmp")

      out = StringIO.new
      err = StringIO.new
      Rapport::CLI::AuthCommands.warn_plain_http("http://crm.example.com", Rapport::CLI.new(out: out, err: err, env: env))
      assert_match "plain http, so the token is sent unencrypted", err.string
    end
  end

  test "an HTML error page prints one line, and ids are escaped into one path segment" do
    paths = []
    handler = lambda do |_m, path, _h, _b|
      paths << path
      [ 502, "<html>\n<head><title>502 Bad Gateway</title></head>\n<body>nginx</body>\n</html>", "text/html" ]
    end
    with_mock_api_server(handler) do |url|
      env = { "RAPPORT_URL" => url, "RAPPORT_TOKEN" => "rap_x", "RAPPORT_CONFIG" => File::NULL }
      code, _out, err = run_cli("contacts", "show", "12/archive x", env: env)
      assert_equal Rapport::CLI::ERROR, code
      assert_equal "rapport: HTTP 502 Error\n", err
      assert_equal "/api/v1/contacts/12%2Farchive%20x", paths.last
    end
  end

  test "remote lists print names as local lists do, say when there is more, and --all pages through" do
    requests = []
    handler = lambda do |_m, path, _h, _b|
      requests << path
      case path
      when %r{\A/api/v1/deals\?}
        second = path.include?("cursor=c2")
        rows = second ? [ { id: 2, name: "Second", contact_id: 7, stage_id: 3, status: "won", value: "5.00" } ] :
          [ { id: 1, name: "First", contact_id: 7, stage_id: 3, status: "open", value: "10.00" } ]
        [ 200, { data: rows, pagination: { has_more: !second, next_cursor: second ? nil : "c2" }, notes: [] } ]
      when "/api/v1/contacts/7" then [ 200, { data: { id: 7, first_name: "Ava", last_name: "Ng" } } ]
      when "/api/v1/schema" then [ 200, { pipelines: [ { stages: [ { id: 3, name: "Proposal" } ] } ], users: [] } ]
      else [ 404, { title: "Not Found" } ]
      end
    end
    with_mock_api_server(handler) do |url|
      env = { "RAPPORT_URL" => url, "RAPPORT_TOKEN" => "rap_x", "RAPPORT_CONFIG" => File::NULL }
      code, out, err = run_cli("deals", "list", "--limit", "1", env: env)
      assert_equal Rapport::CLI::OK, code, err
      # Amounts in the workspace currency; this server names none, so USD.
      assert_equal "1\tFirst\tAva Ng\tProposal\t$10.00\n", out
      assert_match "note: there are more; run again with --offset 1", err

      code, out, err = run_cli("deals", "list", "--all", "--limit", "1", env: env)
      assert_equal Rapport::CLI::OK, code, err
      assert_equal [ "1\tFirst\tAva Ng\tProposal\t$10.00", "2\tSecond\tAva Ng\twon\t$5.00" ], out.lines.map(&:chomp)
      assert_no_match(/there are more/, err)
      assert_includes requests, "/api/v1/deals?include_all=true&limit=1&cursor=c2"

      [ "0", "201", "-1" ].each do |limit|
        code, _out, err = run_cli("deals", "list", "--limit", limit, env: env)
        assert_equal Rapport::CLI::USAGE, code, limit
        assert_match "--limit must be between 1 and 200", err
      end
    end
  end
end
