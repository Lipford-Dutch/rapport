require "test_helper"
require "socket"
require "tmpdir"
require_relative "../../lib/rapport/cli"

class RapportCliRemoteTest < ActiveSupport::TestCase
  def run_cli(*argv, env: {}, input: "")
    out = StringIO.new
    err = StringIO.new
    cli = Rapport::CLI.new(out: out, err: err, input: StringIO.new(input), env: env)
    code = cli.run(argv)
    [ code, out.string, err.string ]
  end

  def with_mock_api_server(handler)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    stop = false

    thread = Thread.new do
      until stop
        ready = IO.select([ server ], nil, nil, 0.1)
        next unless ready

        client = server.accept
        request_line = client.gets
        next unless request_line

        method, full_path, = request_line.split(" ", 3)
        headers = {}
        while (line = client.gets) && line != "\r\n"
          k, v = line.split(":", 2)
          headers[k.downcase] = v.strip
        end
        length = headers["content-length"].to_i
        body = length > 0 ? client.read(length) : ""

        status, resp_body = handler.call(method, full_path, headers, body)
        json = resp_body.is_a?(String) ? resp_body : JSON.generate(resp_body)
        client.write("HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{json.bytesize}\r\nConnection: close\r\n\r\n#{json}")
        client.close
      end
    ensure
      server.close unless server.closed?
    end

    yield "http://127.0.0.1:#{port}"
  ensure
    stop = true
    thread&.join(3)
  end

  test "login, whoami, logout, token-origin pinning, exit code 5 on 401/403, and remote CLI commands bypass Rails boot" do
    Dir.mktmpdir do |dir|
      config_path = File.join(dir, "config.toml")
      requests = []

      handler = lambda do |method, path, headers, body|
        requests << [ method, path, headers["authorization"], body ]
        case [ method, path.split("?").first ]
        when [ "GET", "/api/v1/me" ]
          if headers["authorization"] == "Bearer rap_valid_token"
            [ 200, { user: { id: 1, name: "Owner", email_address: "owner@example.com", role: "owner" }, token: { access_level: "read_write" } } ]
          else
            [ 401, { title: "Unauthorized", detail: "Invalid token" } ]
          end
        when [ "GET", "/api/v1/today" ]
          [ 200, { scope: "mine", date: "2026-12-10", summary: { open_count: 2, open_value: 9000.0, attention_count: 1, taskless_count: 0 }, tasks: [], rotting_deals: [], taskless_deals: [] } ]
        when [ "GET", "/api/v1/events" ]
          [ 200, { data: [ { id: 42, event_type: "deal.won", subject_type: "Deal", subject_id: 301, occurred_at: "2026-12-10T10:00:00Z" } ], pagination: { limit: 50, next_since_id: 42, has_more: false } } ]
        when [ "POST", "/api/v1/deals/301/advance" ]
          [ 403, { title: "Forbidden", detail: "Read-only token" } ]
        else
          [ 404, { title: "Not Found", detail: "Not found" } ]
        end
      end

      with_mock_api_server(handler) do |base_url|
        base_env = { "RAPPORT_CONFIG" => config_path }

        # Invalid token on login -> exit 5
        code, _out, err = run_cli("login", "--url", base_url, "--token", "rap_bad", env: base_env)
        assert_equal Rapport::CLI::AUTH_ERROR, code
        assert_match(/Invalid token/, err)

        # Valid login saves profile to config.toml
        code, out, _err = run_cli("login", "--url", base_url, "--token", "rap_valid_token", "--json", env: base_env)
        assert_equal Rapport::CLI::OK, code
        parsed = JSON.parse(out)
        assert_equal "owner@example.com", parsed.dig("user", "email_address")
        assert File.file?(config_path)

        # Remote whoami works without RAPPORT_URL env (reads config.toml) and NEVER boots Rails
        out_io = StringIO.new
        err_io = StringIO.new
        cli = Rapport::CLI.new(out: out_io, err: err_io, env: base_env)
        cli.define_singleton_method(:boot_rails) { |**| raise "boot_rails must not be called in remote mode" }
        assert_equal Rapport::CLI::OK, cli.run([ "whoami", "--json" ])
        assert_equal "remote", JSON.parse(out_io.string)["mode"]

        # Token-origin pinning: overriding RAPPORT_URL to another host refuses to send saved token (exit 5)
        code, _out, err = run_cli("whoami", env: base_env.merge("RAPPORT_URL" => "https://evil.example.test"))
        assert_equal Rapport::CLI::AUTH_ERROR, code
        assert_match(/Refusing to send saved token/, err)

        # Remote today & events list
        code, out, _err = run_cli("today", "--json", env: base_env)
        assert_equal Rapport::CLI::OK, code
        assert_equal 2, JSON.parse(out).dig("summary", "open_count")

        code, out, _err = run_cli("events", "list", "--since-id", "10", "--types", "deal.*", "--json", env: base_env)
        assert_equal Rapport::CLI::OK, code
        assert_equal [ 42 ], JSON.parse(out).map { |e| e["id"] }

        # 403 on write -> exit 5
        code, _out, _err = run_cli("deals", "advance", "301", env: base_env)
        assert_equal Rapport::CLI::AUTH_ERROR, code

        # Logout removes saved profile
        code, out, _err = run_cli("logout", "--json", env: base_env)
        assert_equal Rapport::CLI::OK, code
        assert_equal true, JSON.parse(out)["removed"]
      end
    end
  end

  test "local CLI parity commands work for today, reports, templates, schedules, views, events, deals advance/reopen, and tasks reopen/reschedule" do
    local_env = { "RAPPORT_CONFIG" => File::NULL, "RAPPORT_USER" => "owner@example.com" }

    code, out, _err = run_cli("today", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert JSON.parse(out).key?("summary")

    code, out, _err = run_cli("reports", "--range", "90d", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert JSON.parse(out).key?("open_pipeline")

    code, out, _err = run_cli("views", "list", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_kind_of Array, JSON.parse(out)

    code, out, _err = run_cli("templates", "list", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_kind_of Array, JSON.parse(out)

    code, out, _err = run_cli("schedules", "list", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_kind_of Array, JSON.parse(out)

    deal = deals(:renewal)
    code, out, _err = run_cli("deals", "advance", deal.id.to_s, "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_equal "proposal", JSON.parse(out)["stage_key"]

    code, _out, _err = run_cli("deals", "win", deal.id.to_s, "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code

    code, out, _err = run_cli("deals", "reopen", deal.id.to_s, "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_equal "open", JSON.parse(out)["status"]

    task = tasks(:call_jordan)
    code, _out, _err = run_cli("tasks", "complete", task.id.to_s, "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code

    code, out, _err = run_cli("tasks", "reopen", task.id.to_s, "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_nil JSON.parse(out)["completed_at"]

    code, out, _err = run_cli("tasks", "reschedule", task.id.to_s, "--due-on", "2027-02-01", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    assert_equal "2027-02-01", JSON.parse(out)["due_on"]

    code, out, _err = run_cli("events", "list", "--types", "deal.*,task.*", "--json", env: local_env)
    assert_equal Rapport::CLI::OK, code
    event_types = JSON.parse(out).map { |e| e["event_type"] }
    assert_includes event_types, "deal.won"
    assert_includes event_types, "task.completed"
  end
end
