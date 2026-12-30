require "test_helper"
require "fileutils"
require "open3"
require "tmpdir"

class RapportMcpTest < ActiveSupport::TestCase
  BIN = Rails.root.join("bin/rapport").to_s
  PROTOCOL_VERSION = "2025-03-26"
  READ_TIMEOUT = 10

  def snapshot_test_db(dir)
    src = ActiveRecord::Base.connection_db_config.database
    dest = File.join(dir, "test.sqlite3")
    FileUtils.cp(src, dest)
    %w[-wal -shm].each do |suffix|
      FileUtils.cp("#{src}#{suffix}", "#{dest}#{suffix}") if File.exist?("#{src}#{suffix}")
    end
  end

  def read_stderr_nonblock(stderr)
    out = +""
    loop do
      chunk = stderr.read_nonblock(4096)
      out << chunk
    end
  rescue IO::WaitReadable, EOFError, IOError
    out
  end

  def terminate_child(stdin, wait_thr)
    stdin.close unless stdin.closed?
    return if wait_thr.join(2)

    Process.kill("TERM", wait_thr.pid)
    return if wait_thr.join(2)

    Process.kill("KILL", wait_thr.pid)
    wait_thr.join(1)
  rescue Errno::ESRCH, IOError
    nil
  end

  def with_mcp_session(*args, client_name: "TestAgent", url: nil)
    Dir.mktmpdir do |dir|
      snapshot_test_db(dir)
      env = { "RAILS_ENV" => "test", "RAPPORT_DATA" => dir, "RAPPORT_USER" => nil, "RAPPORT_URL" => url }
      stdin, stdout, stderr, wait_thr = Open3.popen3(env, BIN, "mcp", *args)
      begin
        stdin.sync = true
        id_seq = 0

        rpc = ->(method, params = {}) do
          id_seq += 1
          frame = { jsonrpc: "2.0", id: id_seq, method: method, params: params }
          stdin.puts(JSON.generate(frame))
          stdin.flush
          ready = IO.select([ stdout ], nil, nil, READ_TIMEOUT)
          flunk "MCP server timed out waiting for #{method} (stderr: #{read_stderr_nonblock(stderr)})" unless ready
          line = stdout.gets
          flunk "MCP server closed stdout on #{method} (stderr: #{read_stderr_nonblock(stderr)})" unless line
          JSON.parse(line)
        end

        notify = ->(method, params = {}) do
          stdin.puts(JSON.generate({ jsonrpc: "2.0", method: method, params: params }))
          stdin.flush
        end

        init_res = rpc.call("initialize", {
          protocolVersion: PROTOCOL_VERSION,
          capabilities: {},
          clientInfo: { name: client_name, version: "1.0.0" }
        })
        notify.call("notifications/initialized")

        yield rpc, init_res
      ensure
        terminate_child(stdin, wait_thr)
        stdout.close unless stdout.closed?
        stderr.close unless stderr.closed?
      end
    end
  end

  test "stdio record links use the configured origin" do
    with_mcp_session(url: "https://crm.example.org") do |rpc, _|
      result = rpc.call("tools/call", { name: "get_record", arguments: { type: "contact", id: 201 } })
      record = JSON.parse(result.dig("result", "content", 0, "text"))
      assert_equal "https://crm.example.org/contacts/201", record["url"]
    end
  end

  test "stdio server lists tools with custom field schemas, reads, writes, attributes agent, and handles errors cleanly" do
    with_mcp_session("--as", "member@example.com", client_name: "CodexAgent") do |rpc, init_res|
      assert_equal "rapport", init_res.dig("result", "serverInfo", "name")
      assert_match(/Sam Chen/, init_res.dig("result", "instructions"))

      tools = rpc.call("tools/list").dig("result", "tools")
      names = tools.map { |t| t["name"] }
      %w[search list_records get_record describe_fields create_record update_record move_deal_stage close_deal log_activity complete_task].each do |tool|
        assert_includes names, tool
      end

      create_tool = tools.find { |t| t["name"] == "create_record" }
      tier_schema = create_tool.dig("inputSchema", "properties", "custom", "properties", "account_tier")
      assert_equal %w[Standard Preferred Enterprise], tier_schema["enum"]

      read_res = rpc.call("tools/call", { name: "get_record", arguments: { type: "contact", id: 201 } })
      assert_not read_res.dig("result", "isError")
      contact = JSON.parse(read_res.dig("result", "content", 0, "text"))
      refute contact.key?("url")
      assert_equal "Jordan", contact["first_name"]

      create_res = rpc.call("tools/call", {
        name: "create_record",
        arguments: {
          type: "contact",
          fields: { first_name: "Morgan", last_name: "Lee", email: "morgan@example.com" },
          custom: { account_tier: "Preferred", priority_score: 88 },
          tags: [ "vip" ]
        }
      })
      assert_not create_res.dig("result", "isError")
      created = JSON.parse(create_res.dig("result", "content", 0, "text"))
      assert_equal "Morgan", created["first_name"]
      assert_equal "Preferred", created.dig("custom", "account_tier")
      assert_equal [ "vip" ], created["tags"]

      move_res = rpc.call("tools/call", {
        name: "move_deal_stage",
        arguments: { deal_id: 301, stage_key: "proposal" }
      })
      assert_not move_res.dig("result", "isError")
      moved = JSON.parse(move_res.dig("result", "content", 0, "text"))
      assert_equal "proposal", moved["stage_key"]

      log_res = rpc.call("tools/call", {
        name: "log_activity",
        arguments: { subject_type: "contact", subject_id: 201, kind: "note", body: "Logged over MCP" }
      })
      assert_not log_res.dig("result", "isError")
      activity = JSON.parse(log_res.dig("result", "content", 0, "text"))
      assert_equal users(:member).id, activity["user_id"]
      assert_equal "CodexAgent", activity["agent_name"]

      bad_res = rpc.call("tools/call", {
        name: "create_record",
        arguments: { type: "contact", fields: { last_name: "MissingFirst" } }
      })
      assert_equal true, bad_res.dig("result", "isError")
      err_text = bad_res.dig("result", "content", 0, "text")
      assert_match(/First name can't be blank/, err_text)
      assert_no_match(/\.rb:\d+/, err_text)

      missing_res = rpc.call("tools/call", {
        name: "get_record",
        arguments: { type: "contact", id: 999_999 }
      })
      assert_equal true, missing_res.dig("result", "isError")
      assert_match(/not found/i, missing_res.dig("result", "content", 0, "text"))
    end
  end

  # In production the log goes to standard output, which is the protocol here.
  test "the production log stays out of the protocol" do
    Dir.mktmpdir do |dir|
      env = { "RAILS_ENV" => "production", "RAPPORT_DATA" => dir, "RAPPORT_LOCAL" => "1",
              "SECRET_KEY_BASE" => "x" * 64, "RAILS_LOG_LEVEL" => "debug" }
      out, status = Open3.capture2e(env, "bin/rails", "db:prepare", chdir: Rails.root.to_s)
      assert status.success?, out

      requests = [
        { id: 1, method: "initialize", params: { protocolVersion: PROTOCOL_VERSION, capabilities: {}, clientInfo: { name: "t", version: "1" } } },
        { id: 2, method: "tools/call", params: { name: "list_records", arguments: { type: "contacts" } } }
      ].map { |request| JSON.generate(jsonrpc: "2.0", **request) }
      out, err, status = Open3.capture3(env, "bin/rapport", "mcp", stdin_data: requests.join("\n") + "\n", chdir: Rails.root.to_s)

      assert status.success?, err
      assert_equal [ 1, 2 ], out.lines.map { |line| JSON.parse(line)["id"] }
      assert_match "SELECT", err
    end
  end

  test "read-only mode omits write tools and refuses calling them" do
    with_mcp_session("--read-only") do |rpc, init_res|
      assert_match(/read-only/i, init_res.dig("result", "instructions"))

      names = rpc.call("tools/list").dig("result", "tools").map { |t| t["name"] }
      assert_includes names, "list_records"
      assert_includes names, "get_record"
      assert_includes names, "search"
      assert_includes names, "describe_fields"
      assert_not_includes names, "create_record"
      assert_not_includes names, "update_record"
      assert_not_includes names, "move_deal_stage"
      assert_not_includes names, "close_deal"
      assert_not_includes names, "log_activity"
      assert_not_includes names, "complete_task"

      denied = rpc.call("tools/call", {
        name: "create_record",
        arguments: { type: "contact", fields: { first_name: "Blocked" } }
      })
      assert denied["error"] || denied.dig("result", "isError"), "expected write tool to be refused in read-only mode"
    end
  end

  test "starting without --as defaults to read-only mode" do
    with_mcp_session do |rpc, init_res|
      assert_match(/read-only/i, init_res.dig("result", "instructions"))
      names = rpc.call("tools/list").dig("result", "tools").map { |t| t["name"] }
      assert_includes names, "list_records"
      assert_not_includes names, "create_record"
    end
  end

  test "starting with unknown or deactivated --as exits 3 before serving" do
    Dir.mktmpdir do |dir|
      snapshot_test_db(dir)
      env = { "RAILS_ENV" => "test", "RAPPORT_DATA" => dir, "RAPPORT_USER" => nil }
      _out, err, status = Open3.capture3(env, BIN, "mcp", "--as", "inactive@example.com")
      assert_equal 3, status.exitstatus
      assert_match(/deactivated/, err)
    end
  end

  test "every tool registered by the MCP server is documented in docs/MCP.md" do
    doc = File.read(Rails.root.join("docs/MCP.md"))
    Rapport::Mcp::Server.registered_tool_names.each do |tool_name|
      assert_includes doc, "`#{tool_name}`", "expected #{tool_name} to be documented in docs/MCP.md"
    end
  end

  test "stdio server rejects unknown/non-settable/retired keys, supports saved views, and truncates long text" do
    with_mcp_session("--as", "owner@example.com") do |rpc, _init_res|
      bad_create = rpc.call("tools/call", {
        name: "create_record",
        arguments: {
          type: "contact",
          fields: { first_name: "Probe", archived_at: "2020-01-01", id: 7777, custom_values: { x: 1 } },
          custom: { nope_key: "v", legacy_code: "old" }
        }
      })
      assert_equal true, bad_create.dig("result", "isError")
      msg = bad_create.dig("result", "content", 0, "text")
      %w[archived_at id custom_values nope_key legacy_code].each { |k| assert_match(/#{k}/, msg) }
      assert_match(/retired/i, msg)

      bad_update = rpc.call("tools/call", {
        name: "update_record",
        arguments: { type: "deal", id: 301, fields: { status: "won", stage_id: 999 } }
      })
      assert_equal true, bad_update.dig("result", "isError")
      umsg = bad_update.dig("result", "content", 0, "text")
      assert_match(/close_deal/, umsg)
      assert_match(/move_deal_stage/, umsg)

      view_res = rpc.call("tools/call", { name: "list_records", arguments: { type: "deal", view: "high_value" } })
      assert_not view_res.dig("result", "isError")
      list_payload = JSON.parse(view_res.dig("result", "content", 0, "text"))
      assert_equal [ 305, 301 ], list_payload["data"].map { |d| d["id"] }
      assert_kind_of Hash, list_payload["pagination"]
      assert_kind_of Array, list_payload["notes"]

      bad_view = rpc.call("tools/call", { name: "list_records", arguments: { type: "deal", view: "missing_view" } })
      assert_equal true, bad_view.dig("result", "isError")
      assert_match(/not found/i, bad_view.dig("result", "content", 0, "text"))

      long_body = "x" * 5_000
      logged = rpc.call("tools/call", {
        name: "log_activity",
        arguments: { subject_type: "contact", subject_id: 201, kind: "note", body: long_body }
      })
      assert_not logged.dig("result", "isError")
      activity = JSON.parse(logged.dig("result", "content", 0, "text"))
      assert_equal 4_000, activity["body"].length
      assert_equal true, activity["truncated"]

      fetched = rpc.call("tools/call", { name: "get_record", arguments: { type: "activity", id: activity["id"] } })
      fetched_body = JSON.parse(fetched.dig("result", "content", 0, "text"))
      assert_equal 4_000, fetched_body["body"].length
      assert_equal true, fetched_body["truncated"]
    end
  end

  test "installing a pack exposes its custom fields in create_record description, schema, and describe_fields" do
    Dir.mktmpdir do |pack_dir|
      File.write(File.join(pack_dir, "pack.yml"), <<~YAML)
        format: 1
        name: sample-pack
        version: "1.0.0"
        description: Fixture pack for MCP schema discovery.
      YAML
      File.write(File.join(pack_dir, "fields.yml"), <<~YAML)
        deal:
          - key: contract_code
            label: Contract code
            type: text
            required: true
      YAML

      result = Rapport::Packs::Installer.install(pack_dir)
      assert result.success?, result.errors.join("; ")

      server = Rapport::Mcp::Server.build(actor: users(:owner))
      create_tool = JSON.parse(JSON.generate(server.tools["create_record"].to_h))
      assert_match(/contract_code/, create_tool["description"])
      assert_equal "string", create_tool.dig("inputSchema", "properties", "custom", "properties", "contract_code", "type")

      fields = Rapport::Records.describe_fields("Deal")["Deal"].map { |f| f[:key] }
      assert_includes fields, "contract_code"
    end
  end

  test "stdio search finds formatted phone numbers by their digits, including same-session writes" do
    with_mcp_session("--as", "owner@example.com") do |rpc, _init_res|
      search = ->(query) do
        res = rpc.call("tools/call", { name: "search", arguments: { query: query } })
        assert_not res.dig("result", "isError"), res.inspect
        JSON.parse(res.dig("result", "content", 0, "text")).map { |h| [ h["record_type"], h["record_id"] ] }
      end

      assert_equal [ [ "Contact", 201 ] ], search.("5550141")

      created = JSON.parse(
        rpc.call("tools/call", {
          name: "create_record",
          arguments: { type: "contact", fields: { first_name: "Dial", last_name: "Tone", phone: "+1 (555) 867-5309" } }
        }).dig("result", "content", 0, "text")
      )
      assert_equal [ [ "Contact", created["id"] ] ], search.("5558675309")
      assert_equal [ [ "Contact", created["id"] ] ], search.("8675309")

      update_res = rpc.call("tools/call", {
        name: "update_record",
        arguments: { type: "contact", id: created["id"], fields: { phone: "555.867.0000" } }
      })
      assert_not update_res.dig("result", "isError")
      assert_empty search.("5558675309")
      assert_equal [ [ "Contact", created["id"] ] ], search.("5558670000")
    end
  end

  test "stdio search uses FTS5 for custom fields, activities with subject, FTS5 syntax, and same-session writes" do
    with_mcp_session("--as", "owner@example.com") do |rpc, _init_res|
      custom_res = rpc.call("tools/call", { name: "search", arguments: { query: "Preferred" } })
      assert_not custom_res.dig("result", "isError")
      custom_hits = JSON.parse(custom_res.dig("result", "content", 0, "text"))
      assert custom_hits.any? { |h| h["record_type"] == "Contact" && h["record_id"] == 201 }

      task_res = rpc.call("tools/call", { name: "search", arguments: { query: "kickoff" } })
      task = JSON.parse(task_res.dig("result", "content", 0, "text")).sole
      assert_equal [ "Task", "/deals/302", true ], task.values_at("record_type", "path", "done")

      activity_res = rpc.call("tools/call", { name: "search", arguments: { query: "Summarised" } })
      assert_not activity_res.dig("result", "isError")
      activity_hits = JSON.parse(activity_res.dig("result", "content", 0, "text"))
      hit = activity_hits.find { |h| h["record_type"] == "Activity" && h["record_id"] == 502 }
      assert hit, "expected activity 502 in search hits: #{activity_hits.inspect}"
      assert_equal "Deal", hit["subject_type"]
      assert_equal 301, hit["subject_id"]

      syntax_res = rpc.call("tools/call", { name: "search", arguments: { query: '"Jordan"* NEAR -excluded' } })
      assert_not syntax_res.dig("result", "isError")
      assert_kind_of Array, JSON.parse(syntax_res.dig("result", "content", 0, "text"))

      created = JSON.parse(
        rpc.call("tools/call", {
          name: "create_record",
          arguments: {
            type: "contact",
            fields: { first_name: "Zelda", last_name: "Quasar" },
            custom: { referral_source: "ZephyrExpo" }
          }
        }).dig("result", "content", 0, "text")
      )

      found_created = JSON.parse(
        rpc.call("tools/call", { name: "search", arguments: { query: "ZephyrExpo" } })
          .dig("result", "content", 0, "text")
      )
      assert found_created.any? { |h| h["record_type"] == "Contact" && h["record_id"] == created["id"] }

      update_res = rpc.call("tools/call", {
        name: "update_record",
        arguments: { type: "contact", id: created["id"], fields: { title: "NebulaLead" } }
      })
      assert_not update_res.dig("result", "isError")

      found_updated = JSON.parse(
        rpc.call("tools/call", { name: "search", arguments: { query: "NebulaLead" } })
          .dig("result", "content", 0, "text")
      )
      assert found_updated.any? { |h| h["record_type"] == "Contact" && h["record_id"] == created["id"] }
    end
  end

  test "every MCP tool rejects unknown arguments with isError naming the argument" do
    with_mcp_session("--as", "owner@example.com") do |rpc, _init_res|
      cases = [
        [ "search", { query: "Jordan", bogus: 1 } ],
        [ "list_records", { type: "contact", bogus: 1 } ],
        [ "get_record", { type: "contact", id: 201, bogus: 1 } ],
        [ "describe_fields", { bogus: 1 } ],
        [ "move_deal_stage", { deal_id: 301, stage_key: "negotiation", bogus: 1 } ],
        [ "close_deal", { deal_id: 301, outcome: "won", bogus: 1 } ],
        [ "log_activity", { subject_type: "contact", subject_id: 201, kind: "note", body: "hi", bogus: 1 } ],
        [ "complete_task", { task_id: 401, bogus: 1 } ]
      ]

      cases.each do |tool_name, args|
        res = rpc.call("tools/call", { name: tool_name, arguments: args })
        assert_nil res["error"], "#{tool_name} returned protocol error: #{res.inspect}"
        assert_equal true, res.dig("result", "isError"), "#{tool_name} should return isError: true"
        assert_match(/bogus/, res.dig("result", "content", 0, "text"), tool_name)
      end
    end
  end

  test "stdio server reports an error on stderr and exits non-zero on a 4 MB+ request line" do
    stdin, stdout, stderr, wait_thr = Open3.popen3(
      { "RAILS_ENV" => "test", "RAPPORT_DATA" => Rapport::DataDir.path.to_s },
      "bin/rapport", "mcp", "--read-only",
      chdir: Rails.root.to_s
    )
    oversized = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"search\",\"arguments\":{\"query\":\"#{'a' * (4 * 1024 * 1024)}\"}}}\n"
    begin
      stdin.write(oversized)
      stdin.flush
    rescue Errno::EPIPE
      # Expected once the server stops reading at the 4 MB limit.
    end
    stdin.close unless stdin.closed?
    assert wait_thr.join(15), "mcp process did not exit"
    err = stderr.read
    assert_not wait_thr.value.success?, "expected non-zero exit, got #{wait_thr.value.exitstatus}"
    assert_match(/4 MB line limit/, err)
  ensure
    stdin&.close unless stdin&.closed?
    stdout&.close unless stdout&.closed?
    stderr&.close unless stderr&.closed?
  end

  test "MCP tool calls reset Current so custom fields added between calls are persisted" do
    server = Rapport::Mcp::Server.build(actor: users(:owner))

    first_res = server.tools["update_record"].call(
      type: "contact",
      id: contacts(:jordan).id,
      custom: { account_tier: "Preferred" }
    )
    assert_not first_res.error?

    # Simulate another process (e.g. the web UI) adding a CustomField without
    # triggering this process's after_save cache clear.
    now = Time.current
    CustomField.insert!({
      record_type: "Contact",
      key: "badge_code",
      label: "Badge code",
      field_type: "text",
      position: 99,
      required: false,
      created_at: now,
      updated_at: now
    })

    update_res = server.tools["update_record"].call(
      type: "contact",
      id: contacts(:jordan).id,
      custom: { badge_code: "B-42" }
    )
    assert_not update_res.error?, update_res.content.first[:text]
    payload = JSON.parse(update_res.content.first[:text])
    assert_equal "B-42", payload.dig("custom", "badge_code")
    assert_equal "B-42", contacts(:jordan).reload.custom_values["badge_code"]
  end

  test "SchemaBuilder preserves schemas when different record types share a custom field key" do
    CustomField.create!(record_type: "Contact", key: "shared_code", label: "Contact code", field_type: "select", options: %w[A B])
    CustomField.create!(record_type: "Company", key: "shared_code", label: "Company code", field_type: "number")

    schema = Rapport::Mcp::SchemaBuilder.custom_fields_schema
    shared = schema.dig(:properties, "shared_code")
    assert_kind_of Array, shared[:anyOf]
    assert_equal 2, shared[:anyOf].size
    assert_includes shared[:anyOf].map { |s| s[:type] }, "string"
    assert_includes shared[:anyOf].map { |s| s[:type] }, "number"
    assert_match(/Contact/, shared[:description])
    assert_match(/Company/, shared[:description])

    # Unique keys keep their direct schema shape.
    tier = schema.dig(:properties, "account_tier")
    assert_equal "string", tier[:type]
    assert_equal %w[Standard Preferred Enterprise], tier[:enum]
  end

  test "describe_fields omits only the pack name from each schema pipeline" do
    tools = Rapport::Mcp::Server.build(actor: users(:owner)).tools
    schema = JSON.parse(tools["describe_schema"].call.content.first[:text])
    fields = JSON.parse(tools["describe_fields"].call.content.first[:text])
    assert schema.fetch("pipelines").first.key?("pack_name")
    assert_equal schema["pipelines"].map { |p| p.except("pack_name") }, fields.fetch("pipelines")
    assert_equal %w[id key name kind subject pack_name], schema.fetch("templates").first.keys
  end

  test "schema and list_records share the acting member's view scope" do
    view = SavedView.create!(record_type: "Contact", name: "My shortlist", created_by: users(:member))
    [ nil, users(:owner), users(:member) ].each do |actor|
      tools = Rapport::Mcp::Server.build(actor: actor).tools
      schema = JSON.parse(tools["describe_schema"].call.content.first[:text])
      visible = actor == users(:member)
      assert_equal visible, schema["saved_views"].any? { |v| v["key"] == view.key }
      assert_equal !visible, tools["list_records"].call(type: "contact", view: view.key).error?
    end
  end
end
