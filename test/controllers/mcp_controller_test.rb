require "test_helper"

class McpControllerTest < ActionDispatch::IntegrationTest
  setup do
    @rw_token = ApiToken.generate_for!(user: users(:owner), name: "MCP RW", agent_label: "ClaudeCode", access_level: "read_write")
    @ro_token = ApiToken.generate_for!(user: users(:member), name: "MCP RO", access_level: "read_only")
  end

  def mcp_rpc(method, params = {}, token: @rw_token.plaintext_token, id: 1)
    headers = {
      "Content-Type" => "application/json",
      "Accept" => "application/json, text/event-stream"
    }
    headers["Authorization"] = "Bearer #{token}" if token
    post "/mcp", params: JSON.generate({ jsonrpc: "2.0", id: id, method: method, params: params }), headers: headers
    JSON.parse(response.body)
  end

  test "unauthenticated or invalid token returns 401 with JSON-RPC 2.0 error frame" do
    res = mcp_rpc("tools/list", {}, token: nil, id: 42)
    assert_response :unauthorized
    assert_equal "2.0", res["jsonrpc"]
    assert_equal 42, res["id"]
    assert_equal(-32001, res.dig("error", "code"))

    res2 = mcp_rpc("tools/list", {}, token: "rap_badtoken", id: 43)
    assert_response :unauthorized
    assert_equal 43, res2["id"]
  end

  test "HTTP MCP initialize, tools/list, tools/call parity, resources, and prompts work statelessly" do
    init = mcp_rpc("initialize", {
      protocolVersion: "2025-03-26",
      capabilities: {},
      clientInfo: { name: "ClaudeCode", version: "1.0" }
    })
    assert_response :success
    assert_equal "rapport", init.dig("result", "serverInfo", "name")

    tools = mcp_rpc("tools/list").dig("result", "tools")
    names = tools.map { |t| t["name"] }
    %w[
      describe_schema get_today get_report render_template
      upsert_record archive_record restore_record
      advance_deal reopen_deal reopen_task reschedule_task
      pin_activity delete_activity start_schedule stop_schedule_run
    ].each do |tool|
      assert_includes names, tool
    end

    # describe_schema includes custom fields, pipelines with probability/rotting_days/hidden, views, users, templates, schedules
    schema_res = mcp_rpc("tools/call", { name: "describe_schema", arguments: {} })
    assert_not schema_res.dig("result", "isError")
    schema = JSON.parse(schema_res.dig("result", "content", 0, "text"))
    assert schema["custom_fields"].key?("Contact")
    assert schema["pipelines"].first["stages"].first.key?("probability")
    assert schema["pipelines"].first["stages"].first.key?("rotting_days")
    assert schema["pipelines"].first["stages"].first.key?("hidden")
    assert schema["users"].any?

    # get_today & get_report
    today_res = mcp_rpc("tools/call", { name: "get_today", arguments: { scope: "team" } })
    assert_not today_res.dig("result", "isError")
    today_data = JSON.parse(today_res.dig("result", "content", 0, "text"))
    assert_equal "team", today_data["scope"]
    assert today_data["summary"].key?("open_count")

    report_res = mcp_rpc("tools/call", { name: "get_report", arguments: { range: "90d" } })
    assert_not report_res.dig("result", "isError")
    report_data = JSON.parse(report_res.dig("result", "content", 0, "text"))
    assert report_data["open_pipeline"].key?("weighted_value")

    # list_records returns consistent { data, pagination, notes }
    list_res = mcp_rpc("tools/call", { name: "list_records", arguments: { type: "contact", limit: 1 } })
    assert_not list_res.dig("result", "isError")
    list_data = JSON.parse(list_res.dig("result", "content", 0, "text"))
    assert_equal 1, list_data["data"].size
    assert_equal 1, list_data.dig("pagination", "limit")
    assert_kind_of Array, list_data["notes"]

    # upsert_record creates then updates
    up1 = mcp_rpc("tools/call", {
      name: "upsert_record",
      arguments: { type: "contact", fields: { first_name: "Ada", last_name: "Lovelace", email: "ada@example.com" } }
    })
    assert_not up1.dig("result", "isError")
    up1_data = JSON.parse(up1.dig("result", "content", 0, "text"))
    assert_equal "created", up1_data["action"]

    up2 = mcp_rpc("tools/call", {
      name: "upsert_record",
      arguments: { type: "contact", fields: { first_name: "Ada", title: "Mathematician", email: "ada@example.com" } }
    })
    assert_not up2.dig("result", "isError")
    up2_data = JSON.parse(up2.dig("result", "content", 0, "text"))
    assert_equal "updated", up2_data["action"]
    assert_equal up1_data.dig("record", "id"), up2_data.dig("record", "id")
    assert_equal "Mathematician", up2_data.dig("record", "title")

    # archive_record & restore_record
    arch = mcp_rpc("tools/call", { name: "archive_record", arguments: { type: "contact", id: up1_data.dig("record", "id") } })
    assert JSON.parse(arch.dig("result", "content", 0, "text"))["archived_at"].present?
    rest = mcp_rpc("tools/call", { name: "restore_record", arguments: { type: "contact", id: up1_data.dig("record", "id") } })
    assert_nil JSON.parse(rest.dig("result", "content", 0, "text"))["archived_at"]

    # advance_deal, close_deal, reopen_deal
    adv = mcp_rpc("tools/call", { name: "advance_deal", arguments: { deal_id: deals(:renewal).id } })
    assert_not adv.dig("result", "isError")
    win = mcp_rpc("tools/call", { name: "close_deal", arguments: { deal_id: deals(:renewal).id, outcome: "won" } })
    assert_equal "won", JSON.parse(win.dig("result", "content", 0, "text"))["status"]
    reopen = mcp_rpc("tools/call", { name: "reopen_deal", arguments: { deal_id: deals(:renewal).id } })
    assert_equal "open", JSON.parse(reopen.dig("result", "content", 0, "text"))["status"]

    # complete_task, reopen_task, reschedule_task
    task_id = tasks(:call_jordan).id
    mcp_rpc("tools/call", { name: "complete_task", arguments: { task_id: task_id } })
    reopened_task = mcp_rpc("tools/call", { name: "reopen_task", arguments: { task_id: task_id } })
    assert_nil JSON.parse(reopened_task.dig("result", "content", 0, "text"))["completed_at"]
    resched = mcp_rpc("tools/call", { name: "reschedule_task", arguments: { task_id: task_id, due_on: "tomorrow" } })
    assert_equal (Date.current + 1).iso8601, JSON.parse(resched.dig("result", "content", 0, "text"))["due_on"]

    # log_activity, pin_activity, delete_activity
    logged = mcp_rpc("tools/call", {
      name: "log_activity",
      arguments: { subject_type: "contact", subject_id: contacts(:jordan).id, kind: "note", body: "Pin me" }
    })
    act = JSON.parse(logged.dig("result", "content", 0, "text"))
    assert_equal "ClaudeCode", act["agent_name"]

    pinned = mcp_rpc("tools/call", { name: "pin_activity", arguments: { activity_id: act["id"], pinned: true } })
    assert JSON.parse(pinned.dig("result", "content", 0, "text"))["pinned_at"].present?

    deleted = mcp_rpc("tools/call", { name: "delete_activity", arguments: { activity_id: act["id"] } })
    assert_equal true, JSON.parse(deleted.dig("result", "content", 0, "text"))["deleted"]

    # render_template, start_schedule, stop_schedule_run
    tpl = MessageTemplate.create!(key: "mcp_hello", name: "Hello", kind: "email", subject: "Hi {{contact.first_name}}", body: "Hello {{contact.full_name}}")
    rendered = mcp_rpc("tools/call", { name: "render_template", arguments: { template: tpl.key, subject_type: "contact", subject_id: contacts(:jordan).id } })
    assert_equal "Hi Jordan", JSON.parse(rendered.dig("result", "content", 0, "text"))["subject"]

    sched = TaskSchedule.create!(key: "mcp_cadence", name: "Cadence", start_trigger: "manual", steps: [ { "day" => 1, "title" => "Day 1 call" } ])
    started = mcp_rpc("tools/call", { name: "start_schedule", arguments: { schedule: sched.key, subject_type: "contact", subject_id: contacts(:jordan).id } })
    run_data = JSON.parse(started.dig("result", "content", 0, "text"))
    assert_equal 1, run_data["tasks"].size

    stopped = mcp_rpc("tools/call", { name: "stop_schedule_run", arguments: { schedule_run_id: run_data["id"] } })
    stop_data = JSON.parse(stopped.dig("result", "content", 0, "text"))
    assert_equal 1, stop_data["removed_tasks"]

    # Resources & Resource Templates
    res_list = mcp_rpc("resources/list").dig("result", "resources")
    assert_includes res_list.map { |r| r["uri"] }, "rapport://schema"
    assert_includes res_list.map { |r| r["uri"] }, "rapport://today"

    schema_read = mcp_rpc("resources/read", { uri: "rapport://schema" })
    assert JSON.parse(schema_read.dig("result", "contents", 0, "text")).key?("pipelines")

    rec_read = mcp_rpc("resources/read", { uri: "rapport://records/contact/#{contacts(:jordan).id}" })
    assert_equal "Jordan", JSON.parse(rec_read.dig("result", "contents", 0, "text"))["first_name"]

    tpl_read = mcp_rpc("resources/read", { uri: "rapport://templates/#{tpl.key}" })
    assert_equal tpl.key, JSON.parse(tpl_read.dig("result", "contents", 0, "text"))["key"]

    # Prompts
    prompt_list = mcp_rpc("prompts/list").dig("result", "prompts")
    assert_equal %w[daily_briefing draft_followup prep_for_call], prompt_list.map { |p| p["name"] }.sort

    briefing = mcp_rpc("prompts/get", { name: "daily_briefing", arguments: { scope: "mine" } })
    assert_includes briefing.dig("result", "messages", 0, "content", "text"), "Today snapshot"

    followup = mcp_rpc("prompts/get", { name: "draft_followup", arguments: { subject_type: "contact", subject_id: contacts(:jordan).id.to_s, template_key: tpl.key } })
    assert_includes followup.dig("result", "messages", 0, "content", "text"), "Hi Jordan"

    prep = mcp_rpc("prompts/get", { name: "prep_for_call", arguments: { subject_type: "company", subject_id: companies(:northstar).id.to_s } })
    assert_includes prep.dig("result", "messages", 0, "content", "text"), "Northstar"

    # Structured error payload
    err_res = mcp_rpc("tools/call", { name: "get_record", arguments: { type: "contact", id: 999_999 } })
    assert_equal true, err_res.dig("result", "isError")
    err_json = JSON.parse(err_res.dig("result", "content", 0, "text"))
    assert_equal "not_found", err_json.dig("error", "code")
  end

  test "read_only token omits write tools and refuses write tool calls over HTTP MCP" do
    names = mcp_rpc("tools/list", {}, token: @ro_token.plaintext_token).dig("result", "tools").map { |t| t["name"] }
    assert_includes names, "describe_schema"
    assert_includes names, "get_today"
    assert_not_includes names, "create_record"
    assert_not_includes names, "upsert_record"
    assert_not_includes names, "archive_record"

    denied = mcp_rpc("tools/call", { name: "create_record", arguments: { type: "contact", fields: { first_name: "Blocked" } } }, token: @ro_token.plaintext_token)
    assert denied["error"] || denied.dig("result", "isError")
  end

  test "per-request server construction picks up newly added custom fields immediately" do
    CustomField.create!(record_type: "Contact", key: "live_http_field", label: "Live HTTP Field", field_type: "text")
    tools = mcp_rpc("tools/list").dig("result", "tools")
    create_tool = tools.find { |t| t["name"] == "create_record" }
    assert create_tool.dig("inputSchema", "properties", "custom", "properties").key?("live_http_field")
  end

  test "enforces configurable rate limit with 429 JSON-RPC 2.0 error frame" do
    prev_limit = ENV["RAPPORT_API_RATE_LIMIT"]
    prev_cache = ActionController::API.cache_store
    ENV["RAPPORT_API_RATE_LIMIT"] = "1"
    ActionController::API.cache_store = ActiveSupport::Cache::MemoryStore.new

    mcp_rpc("tools/list", {}, id: 1)
    assert_response :success

    limited = mcp_rpc("tools/list", {}, id: 2)
    assert_response :too_many_requests
    assert_equal "2.0", limited["jsonrpc"]
    assert_equal 2, limited["id"]
    assert_equal(-32029, limited.dig("error", "code"))
  ensure
    ENV["RAPPORT_API_RATE_LIMIT"] = prev_limit
    ActionController::API.cache_store = prev_cache
  end
end
