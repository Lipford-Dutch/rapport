require "test_helper"

# Link v1 SPEC §4, §6, §7, §9: discovery, the connection document, revoke,
# pause gating, scopes and previews of Rapport records.
class LinkApi::ConnectionsAndPreviewsTest < ActionDispatch::IntegrationTest
  include LinkTestHelper
  include ActiveJob::TestHelper

  test "discovery is link/v1 with no PII" do
    get "/.well-known/lipford-dutch.json"
    assert_response :success
    document = JSON.parse(response.body)
    assert_empty Rapport::Link::Contract.errors("discovery", document)
    assert_equal({ "link" => "/api/link/v1", "mcp" => "/mcp" }, document["endpoints"])
    assert_equal LinkIdentity.instance_id, document["instance_id"]
    assert_no_match(/example\.com|Northstar|owner/i, response.body)
  end

  test "GET /connection answers with the connection document, also while paused" do
    connection = create_cairn_connection!
    get "/api/link/v1/connection", headers: bearer(connection)
    assert_response :success
    document = JSON.parse(response.body)
    assert_empty Rapport::Link::Contract.errors("connection", document)
    assert_equal connection.public_id, document["id"]
    assert_equal "rapport", document.dig("local", "app")
    assert_equal PEER_ORIGIN, document.dig("peer", "origin")

    connection.pause!("owner")
    get "/api/link/v1/connection", headers: bearer(connection)
    assert_response :success
    assert_equal "paused", JSON.parse(response.body)["status"]
    assert_equal "owner", JSON.parse(response.body)["status_reason"]
  end

  test "missing, unknown, and revoked tokens are refused" do
    get "/api/link/v1/connection"
    assert_link_error "unauthorized", :unauthorized

    get "/api/link/v1/connection", headers: { "Authorization" => "Bearer ldlink_#{'2' * 44}" }
    assert_link_error "unauthorized", :unauthorized

    api_token = ApiToken.generate_for!(user: users(:owner), name: "Agent")
    get "/api/link/v1/connection", headers: { "Authorization" => "Bearer #{api_token.plaintext_token}" }
    assert_link_error "unauthorized", :unauthorized

    connection = create_cairn_connection!
    connection.revoke_by_peer!
    get "/api/link/v1/connection", headers: bearer(connection)
    assert_link_error "connection_revoked", :unauthorized
  end

  test "DELETE /connection revokes, idempotently, and stops the peer's other calls" do
    connection = create_cairn_connection!
    2.times do
      delete "/api/link/v1/connection", headers: bearer(connection)
      assert_response :success
      document = JSON.parse(response.body)
      assert_empty Rapport::Link::Contract.errors("connection", document)
      assert_equal %w[revoked peer_revoked], [ document["status"], document["status_reason"] ]
    end
    assert_nil connection.reload.outbound_token
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: [ { type: "deal", id: "301" } ] }), headers: bearer(connection)
    assert_link_error "connection_revoked", :unauthorized
  end

  test "a paused connection answers 423 to everything but GET and DELETE /connection" do
    connection = create_cairn_connection!(status: "paused", status_reason: "restore")
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: [ { type: "deal", id: "301" } ] }), headers: bearer(connection)
    assert_link_error "connection_paused", 423
    get "/api/link/v1/events", headers: bearer(connection)
    assert_link_error "connection_paused", 423
  end

  test "a route needs its scope" do
    connection = create_cairn_connection!(granted_to_peer: [])
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: [ { type: "deal", id: "301" } ] }), headers: bearer(connection)
    assert_link_error "scope_missing", :forbidden
    get "/api/link/v1/events", headers: bearer(connection)
    assert_link_error "scope_missing", :forbidden
    post "/api/link/v1/events", params: "{}", headers: bearer(connection)
    assert_link_error "scope_missing", :forbidden
  end

  test "an unknown link/v1 route is a not_found error document" do
    get "/api/link/v1/nothing"
    assert_link_error "not_found", :not_found
  end

  test "previews show linked records only, as plain text without value or contact details" do
    connection = create_cairn_connection!
    deal = deals(:renewal)
    company = companies(:northstar)
    link_project!(connection, deal)
    link_project!(connection, company, id: "4")

    refs = [
      { url: "#{LOCAL_ORIGIN}/deals/#{deal.id}" },
      { type: "company", id: company.id.to_s },
      { type: "deal", id: deals(:pilot).id.to_s },          # exists, not linked
      { type: "deal", id: "999999" },                       # does not exist
      { url: "https://evil.example.com/deals/#{deal.id}" }, # another origin
      { type: "contact", id: deal.contact_id.to_s }         # contacts are never shared
    ]
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: refs }), headers: bearer(connection)
    assert_response :success
    document = JSON.parse(response.body)
    assert_empty Rapport::Link::Contract.errors("previews-response", document)
    assert_equal 300, document["cache_seconds"]

    previews = document["previews"].map { |item| item["preview"] }
    assert_equal JSON.parse(JSON.generate(refs)), document["previews"].map { |item| item["ref"] }
    assert_equal({ "type" => "deal", "id" => deal.id.to_s, "url" => "#{LOCAL_ORIGIN}/deals/#{deal.id}", "title" => deal.name,
                   "status" => deal.stage.name, "subtitle" => deal.company.name, "updated_at" => deal.updated_at.utc.iso8601 }, previews[0])
    assert_equal company.name, previews[1]["title"]
    assert_equal [ nil, nil, nil, nil ], previews[2..]
    assert_no_match(/4200|4,200|@example\.com|#{Regexp.escape(deal.contact.full_name)}/, response.body)
  end

  test "previews refuse more than 25 refs and malformed requests" do
    connection = create_cairn_connection!
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: Array.new(26) { { type: "deal", id: "1" } } }), headers: bearer(connection)
    assert_link_error "invalid_request", :bad_request
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: [] }), headers: bearer(connection)
    assert_link_error "invalid_request", :bad_request
  end

  test "a peer cannot self-link an unlinked deal or company and read its preview without approval" do
    connection = create_cairn_connection!
    unlinked_deal = deals(:pilot)
    unlinked_company = companies(:harbor)

    project_ref = { "app" => "cairn", "type" => "project", "id" => "3", "url" => "#{PEER_ORIGIN}/projects/3", "title" => "Website rebuild" }
    [ unlinked_deal, unlinked_company ].each do |record|
      event = cairn_event(record, type: "link.created", subject: project_ref)
      body = JSON.generate(event)
      perform_enqueued_jobs do
        post "/api/link/v1/events", params: body, headers: signed_push_headers(connection, body, id: event["id"])
        assert_response :ok
      end
    end

    refs = [
      { type: "deal", id: unlinked_deal.id.to_s },
      { type: "company", id: unlinked_company.id.to_s }
    ]
    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: refs }), headers: bearer(connection)
    assert_response :success
    previews = JSON.parse(response.body)["previews"].map { |item| item["preview"] }
    assert_equal [ nil, nil ], previews, "unapproved peer-initiated links must not expose previews"

    # Outbound deal events must not leak for a pending link either.
    unlinked_deal.reopen!(by: users(:owner))
    assert_equal 0, connection.outbox_events.count
  end
end
