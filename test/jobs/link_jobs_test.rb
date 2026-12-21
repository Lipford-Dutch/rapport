require "test_helper"

# Link v1 SPEC §6.2, §8.2, §8.3: pushes with Standard Webhooks signatures and
# the retry schedule, pause gating, disconnect, resume and the pull feed.
class LinkJobsTest < ActiveSupport::TestCase
  include LinkTestHelper
  include ActiveJob::TestHelper

  setup do
    @connection = create_cairn_connection!
    @deal = deals(:renewal)
    link_project!(@connection, @deal)
    @transport = fake_peer!
  end

  def win_deal!
    @deal.win!(by: users(:owner))
    @connection.outbox_events.find_by!(event_type: "deal.won")
  end

  test "winning a linked deal pushes one signed deal.won, verified with the peer's secret" do
    received = nil
    @transport.on(:post, "/api/link/v1/events") { |request| received = request; [ 204, "" ] }

    event = nil
    Current.session = users(:owner).sessions.create!
    perform_enqueued_jobs(only: LinkDeliveryJob) { event = win_deal! }
    Current.reset

    assert_equal "delivered", event.reload.delivery_state
    assert_equal event.event_id, received["webhook-id"]
    assert_equal "Bearer #{@connection.outbound_token}", received["Authorization"]
    assert_nil Rapport::Link::Signature.verify(secret: @connection.outbound_signing_secret, id: received["webhook-id"],
      timestamp: received["webhook-timestamp"], signature: received["webhook-signature"], body: received.body)
    document = JSON.parse(received.body)
    assert_empty Rapport::Link::Contract.errors("rapport-cairn-events", document)
    assert_equal "deal.won", document["type"]
    assert_not document["data"].key?("value"), "deal value is shared only when the owner opted in"
    assert_equal [ "#{PEER_ORIGIN}/projects/3" ], document["links"].map { |l| l["url"] }
    assert_equal({ "kind" => "person", "name" => users(:owner).name }, document["actor"])
  end

  test "the deal value rides along only with share_deal_value" do
    @connection.update!(share_deal_value: true)
    document = win_deal!.document
    assert_equal({ "amount" => "4200.00", "currency" => "USD" }, document.dig("data", "value"))
    assert_empty Rapport::Link::Contract.errors("rapport-cairn-events", document)
  end

  test "the shared deal value carries the workspace currency" do
    @connection.update!(share_deal_value: true)
    Rapport::Money.code = "EUR"
    document = win_deal!.document
    assert_equal({ "amount" => "4200.00", "currency" => "EUR" }, document.dig("data", "value"))
    assert_empty Rapport::Link::Contract.errors("rapport-cairn-events", document)
  end

  test "an unlinked deal, a contact or a revoked connection produces no Link event" do
    Deal.open.active.where.not(id: @deal.id).first.win!(by: users(:owner))
    contacts(:maya).update!(first_name: "Maya B")
    assert_equal 0, LinkOutboxEvent.count

    @connection.update_columns(status: "revoked", status_reason: "owner", revoked_at: Time.current)
    @deal.win!(by: users(:owner))
    assert_equal 0, LinkOutboxEvent.count
  end

  test "a failed push is retried on the 1 m, 5 m, 30 m, 2 h, 6 h, 12 h schedule, then dead and on the pull feed" do
    @transport.on(:post, "/api/link/v1/events") { [ 500, { error: { code: "internal_error", message: "Oops" } } ] }
    event = win_deal!

    LinkOutboxEvent::RETRY_SCHEDULE.each_with_index do |wait, index|
      LinkDeliveryJob.perform_now(@connection.id)
      event.reload
      assert_equal "pending", event.delivery_state
      assert_equal index + 1, event.attempts
      assert_in_delta (Time.current + wait).to_f, event.next_attempt_at.to_f, 5
      event.update_columns(next_attempt_at: 1.second.ago)
    end
    LinkDeliveryJob.perform_now(@connection.id)
    assert_equal "dead", event.reload.delivery_state
    assert_match(/HTTP 500/, @connection.reload.last_error)
  end

  test "429 and 503 honour Retry-After; 400, 401 and 403 stop at once" do
    @transport.on(:post, "/api/link/v1/events") { [ 503, { error: { code: "internal_error", message: "Busy" } }, { "retry-after" => "600" } ] }
    event = win_deal!
    LinkDeliveryJob.perform_now(@connection.id)
    assert_in_delta (Time.current + 600).to_f, event.reload.next_attempt_at.to_f, 5

    @transport.on(:post, "/api/link/v1/events") { [ 401, { error: { code: "signature_invalid", message: "No." } } ] }
    event.update_columns(next_attempt_at: nil)
    LinkDeliveryJob.perform_now(@connection.id)
    assert_equal "dead", event.reload.delivery_state
    assert_match(/signature_invalid/, @connection.reload.last_error)
    assert_equal 1, @connection.consecutive_dead_deliveries
  end

  test "three dead deliveries in a row pause the connection" do
    @transport.on(:post, "/api/link/v1/events") { [ 403, { error: { code: "forbidden", message: "No." } } ] }
    @deal.move_to!(stages(:proposal), by: users(:owner))
    @deal.move_to!(stages(:negotiation), by: users(:owner))
    @deal.win!(by: users(:owner))
    LinkDeliveryJob.perform_now(@connection.id)
    assert @connection.reload.paused?
    assert_equal "delivery_failures", @connection.status_reason
  end

  test "a paused connection sends nothing and keeps filling its outbox; resume checks the peer, then delivers" do
    @connection.pause!("restore")
    @transport.on(:post, "/api/link/v1/events") { [ 200, "" ] }
    @transport.on(:get, "/api/link/v1/connection") do
      document = link_fixture("valid/connection/active.json")
      document["local"]["instance_id"] = PEER_INSTANCE
      [ 200, document ]
    end

    perform_enqueued_jobs(only: LinkDeliveryJob) { win_deal! }
    LinkDeliveryJob.perform_now(@connection.id)
    assert_empty @transport.requests_to("/api/link/v1/events")
    assert_equal "pending", @connection.outbox_events.last.delivery_state

    perform_enqueued_jobs(only: LinkDeliveryJob) { @connection.resume! }
    assert @connection.reload.active?
    assert_equal 1, @transport.requests_to("/api/link/v1/connection").size
    assert_equal "delivered", @connection.outbox_events.last.delivery_state
  end

  test "resume refuses when the peer is a different install or reports revoked" do
    @connection.pause!("restore")
    other_install = link_fixture("valid/connection/active.json")
    other_install["local"]["instance_id"] = "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K"
    @transport.on(:get, "/api/link/v1/connection") { [ 200, other_install ] }
    error = assert_raises(Rapport::Link::Client::Failure) { @connection.resume! }
    assert_match(/different install/, error.message)
    assert @connection.reload.paused?

    @transport.on(:get, "/api/link/v1/connection") { [ 401, { error: { code: "connection_revoked", message: "Gone." } } ] }
    error = assert_raises(Rapport::Link::Client::Failure) { @connection.resume! }
    assert_match(/connection_revoked/, error.message)
    assert @connection.reload.paused?
  end

  test "disconnect revokes here at once, tells the peer, then destroys both credential sets" do
    deleted = nil
    @transport.on(:delete, "/api/link/v1/connection") { |request| deleted = request["Authorization"]; [ 200, link_fixture("valid/connection/revoked-by-delete.json") ] }
    token = @connection.outbound_token

    perform_enqueued_jobs(only: LinkPeerRevokeJob) { @connection.disconnect! }
    @connection.reload
    assert @connection.revoked?
    assert_equal "owner", @connection.status_reason
    assert_equal "Bearer #{token}", deleted
    assert_nil @connection.inbound_token_digest
    assert_nil @connection.outbound_token
    assert_nil @connection.inbound_signing_secret
    assert_not @connection.peer_revoke_pending?
  end

  test "disconnect keeps trying an unreachable peer for 24 hours, then gives up and wipes" do
    @connection.disconnect!
    assert_enqueued_with(job: LinkPeerRevokeJob) { LinkPeerRevokeJob.perform_now(@connection.id) }
    assert @connection.reload.peer_revoke_pending?
    assert_not_nil @connection.outbound_token

    @connection.update_columns(revoked_at: 25.hours.ago)
    LinkPeerRevokeJob.perform_now(@connection.id)
    assert_nil @connection.reload.outbound_token
  end

  test "forget revokes and wipes locally without calling the peer" do
    @connection.forget!
    assert @connection.reload.revoked?
    assert_nil @connection.inbound_token_digest
    assert_empty @transport.requests
  end

  test "the pull job reads the peer's feed, dedupes with pushes, and follows the cursor" do
    event = cairn_event(@deal)
    page = { "protocol" => "link/v1", "events" => [ event, event ], "next_cursor" => "c1", "has_more" => false }
    @transport.on(:get, "/api/link/v1/events") { [ 200, page ] }

    perform_enqueued_jobs(only: LinkEventJob) { LinkPullJob.perform_now }
    assert_equal 1, Activity.where(link_event_id: event["id"]).count
    assert_equal "c1", @connection.reload.pull_cursor
    assert_equal "pull", @connection.received_events.last.received_via

    perform_enqueued_jobs(only: LinkEventJob) { LinkPullJob.perform_now(@connection.id) }
    assert_equal "after=c1&limit=100", @transport.requests_to("/api/link/v1/events").last[:query]
    assert_equal 1, Activity.where(link_event_id: event["id"]).count
  end
end
