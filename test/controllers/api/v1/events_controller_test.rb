require "test_helper"

class Api::V1::EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:owner)
    @token = ApiToken.generate_for!(user: @owner, name: "Events Test", access_level: "read_only")
    @headers = { "Authorization" => "Bearer #{@token.plaintext_token}" }
  end

  test "records, event feed and webhook envelopes use only the configured origin" do
    original = Rails.configuration.x.rapport_url
    event = DomainEvent.emit!(event_type: "contact.created", subject_type: "Contact", subject_id: 201)
    [ nil, "https://crm.example.org:8443" ].each do |origin|
      Rails.configuration.x.rapport_url = origin
      get "/api/v1/contacts/201", headers: @headers
      record = response.parsed_body.fetch("data")
      get "/api/v1/events", params: { since_id: event.id - 1 }, headers: @headers
      row = response.parsed_body.fetch("data").first
      expected = origin ? { "url" => "#{origin}/contacts/201" } : {}
      assert_equal expected, record.slice("url")
      assert_equal expected, row.slice("url")
      assert_equal expected, event.webhook_payload.stringify_keys.slice("url")
    end
  ensure
    Rails.configuration.x.rapport_url = original
  end

  test "task and activity links use the edit page and parent timeline" do
    original = Rails.configuration.x.rapport_url
    Rails.configuration.x.rapport_url = "https://crm.example.org"
    assert_equal "https://crm.example.org/tasks/401/edit", tasks(:call_jordan).to_cli_hash[:url]
    activity = activities(:intro_call)
    assert_equal "https://crm.example.org/contacts/201#activity_501", activity.to_cli_hash[:url]
    activity.update!(body: "Revised call notes")
    event = DomainEvent.find_by!(event_type: "activity.updated", subject_id: activity.id)
    refute event.payload.key?("url")
    assert_equal activity.to_cli_hash[:url], event.webhook_payload[:url]
  ensure
    Rails.configuration.x.rapport_url = original
  end

  test "requires valid bearer token" do
    get "/api/v1/events"
    assert_response :unauthorized
  end

  test "pulls events with since_id cursor, types filter, and limit" do
    e1 = DomainEvent.emit!(event_type: "contact.created", subject_type: "Contact", subject_id: 201, payload: { first_name: "Maya" })
    e2 = DomainEvent.emit!(event_type: "deal.won", subject_type: "Deal", subject_id: 301, payload: { name: "Renewal" })
    e3 = DomainEvent.emit!(event_type: "deal.stage_changed", subject_type: "Deal", subject_id: 301, payload: { to_stage_key: "proposal" })

    get "/api/v1/events", params: { since_id: e1.id - 1, limit: 2 }, headers: @headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal [ e1.id, e2.id ], body["data"].map { |row| row["id"] }
    assert_equal e2.id, body.dig("pagination", "next_since_id")
    assert_equal true, body.dig("pagination", "has_more")

    # Pull next page using next_since_id
    get "/api/v1/events", params: { since_id: e2.id, limit: 10 }, headers: @headers
    assert_response :success
    page2 = JSON.parse(response.body)
    assert_equal [ e3.id ], page2["data"].map { |row| row["id"] }
    assert_equal false, page2.dig("pagination", "has_more")

    # Filter by wildcard types
    get "/api/v1/events", params: { since_id: e1.id - 1, types: "deal.*" }, headers: @headers
    assert_response :success
    filtered = JSON.parse(response.body)
    assert_equal [ e2.id, e3.id ], filtered["data"].map { |row| row["id"] }
  end

  test "rejects invalid since_id" do
    get "/api/v1/events", params: { since_id: "not-a-number" }, headers: @headers
    assert_response :unprocessable_content
  end

  test "openapi.json and skill.md document /api/v1/events" do
    get "/api/v1/openapi.json", headers: @headers
    assert_response :success
    spec = JSON.parse(response.body)
    assert spec.dig("paths", "/api/v1/events", "get")
    assert spec.dig("components", "schemas", "DomainEvent")

    get "/api/v1/skill.md", headers: @headers
    assert_response :success
    assert_includes response.body, "/api/v1/events"
  end
end
