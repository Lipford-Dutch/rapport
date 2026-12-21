require "test_helper"

class ApiV1Test < ActionDispatch::IntegrationTest
  setup do
    @rw_token = ApiToken.generate_for!(user: users(:owner), name: "API RW", agent_label: "SyncBot", access_level: "read_write")
    @ro_token = ApiToken.generate_for!(user: users(:member), name: "API RO", access_level: "read_only")
  end

  def auth_headers(token = @rw_token.plaintext_token, extra = {})
    { "Authorization" => "Bearer #{token}", "Accept" => "application/json" }.merge(extra)
  end

  def json_headers(token = @rw_token.plaintext_token, extra = {})
    auth_headers(token, { "Content-Type" => "application/json" }.merge(extra))
  end

  test "authentication, RFC 9457 problem+json errors, and read_only enforcement" do
    get "/api/v1/me"
    assert_response :unauthorized
    assert_equal "application/problem+json", response.media_type
    problem = JSON.parse(response.body)
    assert_equal 401, problem["status"]
    assert problem["title"].present?

    get "/api/v1/me", headers: auth_headers
    assert_response :success
    me = JSON.parse(response.body)
    assert_equal users(:owner).email_address, me.dig("user", "email_address")
    assert_equal "read_write", me.dig("token", "access_level")

    # Read-only token can read, but cannot write.
    get "/api/v1/contacts", headers: auth_headers(@ro_token.plaintext_token)
    assert_response :success

    post "/api/v1/contacts",
      params: JSON.generate({ first_name: "Blocked" }),
      headers: json_headers(@ro_token.plaintext_token)
    assert_response :forbidden
    assert_equal "application/problem+json", response.media_type
    assert_equal 403, JSON.parse(response.body)["status"]

    # 404 Problem JSON
    get "/api/v1/contacts/999999", headers: auth_headers
    assert_response :not_found
    assert_equal "application/problem+json", response.media_type
  end

  test "opaque Base64 cursor pagination works and rejects invalid cursors" do
    get "/api/v1/contacts", params: { limit: 1 }, headers: auth_headers
    assert_response :success
    page1 = JSON.parse(response.body)
    assert_equal 1, page1["data"].size
    assert_equal true, page1.dig("pagination", "has_more")
    cursor = page1.dig("pagination", "next_cursor")
    assert cursor.present?

    get "/api/v1/contacts", params: { limit: 1, cursor: cursor }, headers: auth_headers
    assert_response :success
    page2 = JSON.parse(response.body)
    assert_equal 1, page2["data"].size
    assert_not_equal page1["data"].first["id"], page2["data"].first["id"]

    get "/api/v1/contacts", params: { cursor: "!!!not-valid-base64!!!" }, headers: auth_headers
    assert_response :unprocessable_content
    assert_equal "application/problem+json", response.media_type
  end

  test "Idempotency-Key replays canonicalized JSON and rejects conflicting payloads" do
    key = "idem-contact-#{SecureRandom.hex(4)}"
    body_a = '{"first_name": "Grace", "last_name": "Hopper", "email": "grace@example.com"}'
    # Same payload with reordered keys and extra whitespace
    body_b = "{\n  \"email\": \"grace@example.com\",\n  \"last_name\": \"Hopper\",\n  \"first_name\": \"Grace\"\n}"
    body_c = '{"first_name": "Different", "last_name": "Person"}'

    assert_difference("Contact.count", 1) do
      post "/api/v1/contacts", params: body_a, headers: json_headers(@rw_token.plaintext_token, "Idempotency-Key" => key)
      assert_response :created
      assert_nil response.headers["Idempotency-Replayed"]
      @first_id = JSON.parse(response.body).dig("data", "id")

      post "/api/v1/contacts", params: body_b, headers: json_headers(@rw_token.plaintext_token, "Idempotency-Key" => key)
      assert_response :created
      assert_equal "true", response.headers["Idempotency-Replayed"]
      assert_equal @first_id, JSON.parse(response.body).dig("data", "id")
    end

    post "/api/v1/contacts", params: body_c, headers: json_headers(@rw_token.plaintext_token, "Idempotency-Key" => key)
    assert_response :unprocessable_content
    assert_equal "application/problem+json", response.media_type
    assert_match(/Conflict/i, JSON.parse(response.body)["title"])
  end

  test "contacts, companies timeline, deals lifecycle, tasks, and activities endpoints" do
    # Company + rolled-up timeline
    get "/api/v1/companies/#{companies(:northstar).id}/timeline", headers: auth_headers
    assert_response :success
    timeline = JSON.parse(response.body)
    assert_kind_of Array, timeline["data"]

    # Deal create with expected_close_on, move, advance, win, reopen, lose, archive, restore, stage_changes
    post "/api/v1/deals",
      params: JSON.generate({
        name: "API Deal",
        contact_id: contacts(:jordan).id,
        value: 15000,
        expected_close_on: "2027-01-15"
      }),
      headers: json_headers
    assert_response :created
    deal_id = JSON.parse(response.body).dig("data", "id")
    assert_equal "2027-01-15", JSON.parse(response.body).dig("data", "expected_close_on")

    post "/api/v1/deals/#{deal_id}/advance", headers: json_headers
    assert_response :success

    post "/api/v1/deals/#{deal_id}/move", params: JSON.generate({ stage_key: "proposal" }), headers: json_headers
    assert_response :success
    assert_equal "proposal", JSON.parse(response.body).dig("data", "stage_key")

    get "/api/v1/deals/#{deal_id}/stage_changes", headers: auth_headers
    assert_response :success
    assert JSON.parse(response.body)["data"].size >= 2

    post "/api/v1/deals/#{deal_id}/win", headers: json_headers
    assert_equal "won", JSON.parse(response.body).dig("data", "status")

    post "/api/v1/deals/#{deal_id}/reopen", headers: json_headers
    assert_equal "open", JSON.parse(response.body).dig("data", "status")

    post "/api/v1/deals/#{deal_id}/lose", params: JSON.generate({ reason: "Budget" }), headers: json_headers
    assert_equal "lost", JSON.parse(response.body).dig("data", "status")

    post "/api/v1/deals/#{deal_id}/archive", headers: json_headers
    assert JSON.parse(response.body).dig("data", "archived_at").present?

    post "/api/v1/deals/#{deal_id}/restore", headers: json_headers
    assert_nil JSON.parse(response.body).dig("data", "archived_at")

    # Task lifecycle
    post "/api/v1/tasks", params: JSON.generate({ title: "API Task", due_on: Date.current.iso8601 }), headers: json_headers
    assert_response :created
    task_id = JSON.parse(response.body).dig("data", "id")

    post "/api/v1/tasks/#{task_id}/complete", headers: json_headers
    assert JSON.parse(response.body).dig("data", "completed_at").present?

    post "/api/v1/tasks/#{task_id}/reopen", headers: json_headers
    assert_nil JSON.parse(response.body).dig("data", "completed_at")

    post "/api/v1/tasks/#{task_id}/reschedule", params: JSON.generate({ due_on: "next_week" }), headers: json_headers
    assert_equal Date.current.next_week.iso8601, JSON.parse(response.body).dig("data", "due_on")

    # Activity lifecycle (create, pin, unpin, delete)
    post "/api/v1/activities",
      params: JSON.generate({ subject_type: "contact", subject_id: contacts(:jordan).id, kind: "call", body: "Discussed renewal" }),
      headers: json_headers
    assert_response :created
    act_id = JSON.parse(response.body).dig("data", "id")
    assert_equal "SyncBot", JSON.parse(response.body).dig("data", "agent_name")

    post "/api/v1/activities/#{act_id}/pin", headers: json_headers
    assert JSON.parse(response.body).dig("data", "pinned_at").present?

    post "/api/v1/activities/#{act_id}/unpin", headers: json_headers
    assert_nil JSON.parse(response.body).dig("data", "pinned_at")

    delete "/api/v1/activities/#{act_id}", headers: auth_headers
    assert_response :success
    assert_equal true, JSON.parse(response.body)["deleted"]
  end

  test "search, today, reports, saved_views, templates render, schedules, files, and bulk" do
    get "/api/v1/search", params: { q: "Jordan" }, headers: auth_headers
    assert_response :success
    assert JSON.parse(response.body)["data"].any?

    get "/api/v1/today", params: { scope: "mine" }, headers: auth_headers
    assert_response :success
    assert JSON.parse(response.body).key?("summary")

    get "/api/v1/reports/summary", params: { range: "90d" }, headers: auth_headers
    assert_response :success
    assert JSON.parse(response.body).key?("open_pipeline")

    get "/api/v1/saved_views", headers: auth_headers
    assert_response :success
    assert JSON.parse(response.body)["data"].any?

    # Templates + render works even for read_only token!
    tpl = MessageTemplate.create!(key: "api_welcome", name: "Welcome", kind: "email", subject: "Welcome {{contact.first_name}}", body: "Hi {{contact.first_name}}")
    post "/api/v1/templates/#{tpl.key}/render",
      params: JSON.generate({ subject_type: "contact", subject_id: contacts(:jordan).id }),
      headers: json_headers(@ro_token.plaintext_token)
    assert_response :success
    assert_equal "Welcome Jordan", JSON.parse(response.body).dig("data", "subject")

    # Schedules start & stop
    sched = TaskSchedule.create!(key: "api_follow", name: "API Follow", start_trigger: "manual", steps: [ { "day" => 2, "title" => "Check in" } ])
    post "/api/v1/schedules/#{sched.key}/start",
      params: JSON.generate({ subject_type: "contact", subject_id: contacts(:jordan).id }),
      headers: json_headers
    assert_response :created
    run_id = JSON.parse(response.body).dig("data", "id")

    post "/api/v1/schedule_runs/#{run_id}/stop", headers: json_headers
    assert_response :success
    assert_equal 1, JSON.parse(response.body).dig("data", "removed_tasks")

    # Files multipart upload, list, sandboxed download, delete
    file = fixture_file_upload("test/fixtures/files/welcome.txt", "text/plain")
    post "/api/v1/contacts/#{contacts(:jordan).id}/files",
      params: { file: file },
      headers: auth_headers
    assert_response :created
    file_id = JSON.parse(response.body).dig("data", 0, "id")

    get "/api/v1/contacts/#{contacts(:jordan).id}/files", headers: auth_headers
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["data"].size

    get "/api/v1/contacts/#{contacts(:jordan).id}/files/#{file_id}", headers: auth_headers
    assert_response :success
    assert_equal "sandbox", response.headers["Content-Security-Policy"]
    assert_includes response.headers["Content-Disposition"], "attachment"

    delete "/api/v1/contacts/#{contacts(:jordan).id}/files/#{file_id}", headers: auth_headers
    assert_response :success
    assert_equal true, JSON.parse(response.body)["deleted"]

    # Bulk operations: non-atomic & atomic rollback
    post "/api/v1/bulk",
      params: JSON.generate({
        operations: [
          { op: "create", type: "contact", fields: { first_name: "Bulk1", email: "bulk1@example.com" } },
          { op: "create", type: "contact", fields: { last_name: "MissingFirst" } }
        ]
      }),
      headers: json_headers
    assert_response :success
    bulk = JSON.parse(response.body)
    assert_equal 1, bulk["succeeded"]
    assert_equal 1, bulk["failed"]

    assert_no_difference("Contact.count") do
      post "/api/v1/bulk",
        params: JSON.generate({
          atomic: true,
          operations: [
            { op: "create", type: "contact", fields: { first_name: "RolledBack", email: "rb@example.com" } },
            { op: "create", type: "contact", fields: { last_name: "MissingFirst" } }
          ]
        }),
        headers: json_headers
      assert_response :unprocessable_content
    end
  end

  test "dynamic OpenAPI 3.1 covers every /api/v1 route and skill.md reflects workspace schema" do
    get "/api/v1/openapi.json", headers: auth_headers
    assert_response :success
    spec = JSON.parse(response.body)
    assert_equal "3.1.0", spec["openapi"]
    assert spec.dig("components", "schemas", "Contact", "properties", "custom", "properties").key?("account_tier")

    # Verify every /api/v1 Rails route is documented in openapi.json
    documented = spec["paths"].keys.to_set
    api_routes = Rails.application.routes.routes.filter_map do |r|
      path = r.path.spec.to_s.sub(/\(\.:format\)\z/, "")
      next unless path.start_with?("/api/v1/")
      next if path == "/api/v1/*path"

      path.gsub(/:(\w+)/, '{\1}')
    end.uniq

    api_routes.each do |route_path|
      assert_includes documented, route_path, "OpenAPI 3.1 spec is missing route #{route_path}"
    end

    get "/api/v1/skill.md", headers: auth_headers
    assert_response :success
    assert_equal "text/markdown; charset=utf-8", response.content_type
    assert_includes response.body, "rapport CRM — Instance Skill Guide"
    assert_includes response.body, "account_tier"
    assert_includes response.body, "proposal"
  end

  test "enforces configurable rate limit with 429 Problem JSON" do
    prev_limit = ENV["RAPPORT_API_RATE_LIMIT"]
    prev_cache = ActionController::API.cache_store
    ENV["RAPPORT_API_RATE_LIMIT"] = "2"
    ActionController::API.cache_store = ActiveSupport::Cache::MemoryStore.new

    2.times do
      get "/api/v1/me", headers: auth_headers
      assert_response :success
    end

    get "/api/v1/me", headers: auth_headers
    assert_response :too_many_requests
    assert_equal "application/problem+json", response.media_type
    assert_equal "60", response.headers["Retry-After"]
    assert_equal 429, JSON.parse(response.body)["status"]
  ensure
    ENV["RAPPORT_API_RATE_LIMIT"] = prev_limit
    ActionController::API.cache_store = prev_cache
  end

  test "task search links and saved views respect the token user" do
    Rapport::Search.rebuild!
    get "/api/v1/search", params: { q: "price list" }, headers: auth_headers
    assert_equal "/today", response.parsed_body["data"].sole["path"]
    view = SavedView.create!(record_type: "Contact", name: "Silent prospects", created_by: users(:member))
    %w[saved_views schema skill.md].each do |endpoint|
      get "/api/v1/#{endpoint}", headers: auth_headers
      assert_response :success
      assert_no_match view.name, response.body
    end
    get "/api/v1/saved_views/#{view.key}", headers: auth_headers
    assert_response :not_found
    get "/api/v1/contacts", params: { view: view.key }, headers: auth_headers
    assert_response :not_found
    get "/api/v1/saved_views/#{view.id}", headers: auth_headers(@ro_token.plaintext_token)
    assert_equal view.name, response.parsed_body["data"]["name"]
  end
end
