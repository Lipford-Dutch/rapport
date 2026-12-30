require "test_helper"

# Link v1 SPEC §8, §11.4, §11.5: signed pushes (Standard Webhooks), dedupe
# by webhook-id, Cairn milestones on the deal timeline, and the pull feed.
class LinkApi::EventsControllerTest < ActionDispatch::IntegrationTest
  include LinkTestHelper
  include ActiveJob::TestHelper

  setup do
    @connection = create_cairn_connection!
    @deal = deals(:renewal)
    link_project!(@connection, @deal)
  end

  def push(event, body: JSON.generate(event), id: event["id"], **options)
    post "/api/link/v1/events", params: body, headers: signed_push_headers(@connection, body, id: id, **options)
  end

  test "a signed Cairn milestone becomes one system timeline note by Cairn, without touching last activity" do
    last_activity = @deal.last_activity_at
    event = cairn_event(@deal)

    perform_enqueued_jobs { push(event) }
    assert_response :ok

    note = Activity.find_by!(link_event_id: event["id"])
    assert_equal @deal, note.subject
    assert note.system_entry
    assert_equal "Cairn", note.agent_name
    assert_nil note.user
    assert_equal "note", note.kind
    assert_equal "Cairn: To-do list 'Launch checklist' completed (12 of 18 done)", note.body
    assert_equal "#{PEER_ORIGIN}/projects/3/todo_lists/31", note.link_url
    assert_equal Time.utc(2026, 12, 28, 17, 30), note.occurred_at
    assert_equal last_activity, @deal.reload.last_activity_at, "system entries never reset deal rotting"
    assert_equal "noted", @connection.received_events.last.outcome
  end

  test "the same webhook-id twice is acknowledged and ignored" do
    event = cairn_event(@deal)
    perform_enqueued_jobs do
      push(event)
      assert_response :ok
      push(event, timestamp: Time.now.to_i + 1)
      assert_response :ok
    end
    assert_equal 1, Activity.where(link_event_id: event["id"]).count
    assert_equal 1, @connection.received_events.where(event_id: event["id"]).count
  end

  test "every SPEC §11.5 event type writes its sentence" do
    expected = {
      "project.created" => "Cairn: Project 'Website rebuild' started from template 'Client onboarding'",
      "hill_chart.milestone" => "Cairn: Website rebuild is done (hill chart reached 100)",
      "project.archived" => "Cairn: Project 'Website rebuild' archived",
      "project.restored" => "Cairn: Project 'Website rebuild' restored"
    }
    perform_enqueued_jobs do
      expected.each_key { |type| push(cairn_event(@deal, type: type)); assert_response :ok }
      push(cairn_event(@deal, type: "hill_chart.milestone", data: { "project" => cairn_project, "milestone" => "over_the_hill", "position" => 62 }))
    end
    bodies = @deal.activities.where(agent_name: "Cairn").pluck(:body)
    expected.each_value { |body| assert_includes bodies, body }
    assert_includes bodies, "Cairn: Website rebuild is over the hill"
  end

  test "a bad signature, a stale or future timestamp, a re-serialized body and a mismatched id are refused" do
    freeze_time # One tick would bring the time 301 s ahead inside the 300 s window.
    event = cairn_event(@deal)
    body = JSON.generate(event)

    post "/api/link/v1/events", params: body, headers: signed_push_headers(@connection, body, id: event["id"], secret: Rapport::Link::Tokens.signing_secret)
    assert_link_error "signature_invalid", :unauthorized

    push(event, timestamp: Time.now.to_i - 301)
    assert_link_error "timestamp_out_of_window", :unauthorized
    push(event, timestamp: Time.now.to_i + 301)
    assert_link_error "timestamp_out_of_window", :unauthorized

    headers = signed_push_headers(@connection, body, id: event["id"]).merge("webhook-timestamp" => "soon")
    post "/api/link/v1/events", params: body, headers: headers
    assert_link_error "timestamp_out_of_window", :unauthorized

    signed = signed_push_headers(@connection, body, id: event["id"])
    post "/api/link/v1/events", params: JSON.pretty_generate(event), headers: signed
    assert_link_error "signature_invalid", :unauthorized

    tampered = body.sub("Launch checklist", "Launch checklisT")
    post "/api/link/v1/events", params: tampered, headers: signed
    assert_link_error "signature_invalid", :unauthorized

    other_id = Rapport::Link::Tokens.event_id
    post "/api/link/v1/events", params: body, headers: signed_push_headers(@connection, body, id: other_id)
    assert_link_error "invalid_request", :bad_request

    assert_equal 0, @connection.received_events.count
    assert_equal 0, Activity.where(agent_name: "Cairn").count
  end

  test "a second v1 signature in the header (secret rotation) is accepted" do
    event = cairn_event(@deal)
    body = JSON.generate(event)
    headers = signed_push_headers(@connection, body, id: event["id"])
    headers["webhook-signature"] = "v1,#{Base64.strict_encode64('x' * 32)} v2,ignored #{headers['webhook-signature']}"
    post "/api/link/v1/events", params: body, headers: headers
    assert_response :ok
  end

  test "events outside the profile, from another install, or not linked are refused or ignored" do
    foreign = cairn_event(@deal)
    foreign["source"]["instance_id"] = "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K"
    push(foreign)
    assert_link_error "invalid_request", :bad_request

    closed = cairn_event(@deal)
    closed["data"]["notes"] = "private"
    push(closed)
    assert_link_error "invalid_request", :bad_request

    unlinked = cairn_event(deals(:pilot))
    perform_enqueued_jobs { push(unlinked) }
    assert_response :ok
    assert_equal "nothing_linked", @connection.received_events.find_by(event_id: unlinked["id"]).outcome
    assert_empty deals(:pilot).activities.where(agent_name: "Cairn")

    elsewhere = cairn_event(@deal)
    elsewhere["links"][0]["url"] = "https://evil.example.com/deals/#{@deal.id}"
    perform_enqueued_jobs { push(elsewhere) }
    assert_equal "no_local_record", @connection.received_events.find_by(event_id: elsewhere["id"]).outcome
  end

  test "an event caused by one of Rapport's own events is ignored (loop guard)" do
    own = @connection.outbox_events.create!(event_id: Rapport::Link::Tokens.event_id, event_type: "deal.won", body: "{}", occurred_at: Time.current)
    event = cairn_event(@deal, cause: own.event_id)
    perform_enqueued_jobs { push(event) }
    assert_response :ok
    assert_equal "ignored_loop", @connection.received_events.last.outcome
    assert_nil Activity.find_by(link_event_id: event["id"])
  end

  test "a paused connection refuses pushes with 423 and keeps nothing" do
    @connection.pause!("restore")
    push(cairn_event(@deal))
    assert_link_error "connection_paused", 423
    assert_equal 0, @connection.received_events.count
  end

  test "project.created and link.created from Cairn wait for approval on an unlinked deal, and auto-accept when already linked" do
    deal = deals(:pilot)
    perform_enqueued_jobs do
      push(cairn_event(deal, type: "project.created"))
    end
    pending_link = LinkedRecord.find_by!(link_connection: @connection, subject: deal, remote_type: "project", remote_id: "3")
    assert pending_link.pending?
    assert_equal 0, deal.activities.where(agent_name: "Cairn").count, "unapproved peer links write no timeline entry"

    # Approving the link opens it; subsequent peer links on the same deal auto-accept.
    pending_link.approve!(by: users(:member))
    card = { "app" => "cairn", "type" => "card", "id" => "88", "url" => "#{PEER_ORIGIN}/projects/3/cards/88", "title" => "Kickoff" }
    perform_enqueued_jobs { push(cairn_event(deal, type: "link.created", subject: card)) }
    card_link = LinkedRecord.find_by!(subject: deal, remote_type: "card", remote_id: "88")
    assert card_link.accepted?

    perform_enqueued_jobs { push(cairn_event(deal, type: "link.deleted", subject: card)) }
    assert_not LinkedRecord.exists?(subject: deal, remote_type: "card", remote_id: "88")
    assert_equal 0, deal.activities.where(agent_name: "Cairn").count, "link events write no timeline entry"
  end

  test "a Cairn event expires the cached preview of its project" do
    link = LinkedRecord.find_by!(subject: @deal)
    link.update!(preview: { "title" => "Website rebuild" }, preview_state: "ok", preview_fetched_at: Time.current, preview_attempted_at: Time.current)
    perform_enqueued_jobs { push(cairn_event(@deal)) }
    assert_nil link.reload.preview_fetched_at
  end

  # ------------------------------------------------------------- pull feed

  test "a linked deal sends each stage as it was at that hop" do
    Deal.transaction do
      @deal.move_to!(stages(:proposal), by: users(:owner))
      @deal.move_to!(stages(:negotiation), by: users(:owner))
    end

    data = @connection.outbox_events.order(:id).map { |event| event.document.fetch("data") }
    assert_equal %w[Proposal Negotiation], data.pluck("to_stage")
    assert_equal %w[Proposal Negotiation], data.map { |hop| hop.dig("deal", "stage") }
  end

  test "the pull feed serves this connection's outbox oldest first with an opaque cursor" do
    other = create_cairn_connection!.tap { |c| c.update_columns(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K") }
    link_project!(other, @deal, id: "9")
    @deal.move_to!(stages(:proposal), by: users(:owner))
    @deal.move_to!(stages(:negotiation), by: users(:owner))
    @deal.win!(by: users(:owner))
    assert_equal 3, @connection.outbox_events.count

    get "/api/link/v1/events", params: { limit: 2 }, headers: bearer(@connection)
    assert_response :success
    page = JSON.parse(response.body)
    assert_empty Rapport::Link::Contract.errors("events-page", page)
    assert_equal %w[deal.stage_changed deal.stage_changed], page["events"].map { |e| e["type"] }
    assert page["has_more"]
    page["events"].each { |e| assert_empty Rapport::Link::Contract.errors("rapport-cairn-events", e) }
    assert page["events"].all? { |e| e["links"].all? { |l| l["id"] == "3" } }, "another connection's links never appear"

    get "/api/link/v1/events", params: { after: page["next_cursor"] }, headers: bearer(@connection)
    page2 = JSON.parse(response.body)
    assert_equal %w[deal.won], page2["events"].map { |e| e["type"] }
    assert_not page2["has_more"]
    assert page2["next_cursor"].present?

    get "/api/link/v1/events", params: { after: page2["next_cursor"] }, headers: bearer(@connection)
    page3 = JSON.parse(response.body)
    assert_empty page3["events"]
    assert_equal page2["next_cursor"], page3["next_cursor"], "keep the cursor and poll later"
  end

  test "the pull feed of an empty outbox has a null cursor; bad and expired cursors are refused" do
    get "/api/link/v1/events", headers: bearer(@connection)
    page = JSON.parse(response.body)
    assert_equal({ "protocol" => "link/v1", "events" => [], "next_cursor" => nil, "has_more" => false }, page)

    get "/api/link/v1/events", params: { after: "1.#{15.days.ago.to_i}" }, headers: bearer(@connection)
    assert_link_error "cursor_expired", :gone
    get "/api/link/v1/events", params: { after: "nonsense" }, headers: bearer(@connection)
    assert_link_error "invalid_request", :bad_request
    get "/api/link/v1/events", params: { limit: 101 }, headers: bearer(@connection)
    assert_link_error "invalid_request", :bad_request
  end
end
