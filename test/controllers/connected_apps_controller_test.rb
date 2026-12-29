require "test_helper"

# Settings -> Connected apps (Link v1 SPEC §2.2, §5.1, §6.2): owner only.
class ConnectedAppsControllerTest < ActionDispatch::IntegrationTest
  include LinkTestHelper
  include ActiveJob::TestHelper

  setup do
    @rapport_url = Rails.configuration.x.rapport_url
    Rails.configuration.x.rapport_url = LOCAL_ORIGIN
  end

  teardown { Rails.configuration.x.rapport_url = @rapport_url }

  test "members cannot see or change connected apps" do
    sign_in_as users(:member)
    get connected_apps_path
    assert_response :forbidden
    post pairing_codes_connected_apps_path
    assert_response :forbidden
    connection = create_cairn_connection!
    patch disconnect_connected_app_path(connection)
    assert_response :forbidden
    assert connection.reload.active?
  end

  test "the empty state names no other app" do
    sign_in_as users(:owner)
    get connected_apps_path
    assert_response :success
    assert_includes response.body, "Connect another app by its address."
    assert_no_match(/cairn|datum|techat|penciled|onq/i, response.body)
  end

  test "the page offers two paths, permissions in sentences, and network settings under Advanced" do
    sign_in_as(users(:owner))
    get connected_apps_path
    assert_response :success
    assert_select "details.connect-path summary", text: /I have a code from the other app/
    assert_select "details.connect-path summary", text: /Make a code for the other app/
    assert_select "details.connect-path:not([open])", 2
    assert_select "details.connect-path form[action=?]", connect_connected_apps_path
    assert_select "details.connect-path form[action=?]", pairing_codes_connected_apps_path
    assert_select "label", text: "See previews of the records linked to it"
    assert_select "label .mono", false, "scope ids are not part of a label"
    assert_select "details.advanced input[name=allow_private]", 2
    assert_select "details.advanced input[name=server_origin]", 2
  end

  test "the owner makes a pairing code, shown once with this install's origin" do
    sign_in_as users(:owner)
    assert_difference "LinkPairingCode.count", 1 do
      post pairing_codes_connected_apps_path, params: { scopes: %w[previews:read events:read bogus:write], receives_push: "1" }
    end
    assert_response :created
    code = LinkPairingCode.last
    plain = response.body[/ldpair_[1-9A-HJ-NP-Za-km-z]{24}/]
    assert plain
    assert_equal code.code_digest, Digest::SHA256.hexdigest(plain)
    assert_equal %w[previews:read events:read], code.scopes
    assert_equal LOCAL_ORIGIN, code.local_origin
    assert_includes response.body, LOCAL_ORIGIN

    get connected_apps_path
    assert_no_match(/#{plain}/, response.body, "a code is shown only once")
  end

  test "the owner connects to another app by address and code" do
    sign_in_as users(:owner)
    transport = fake_peer!
    transport.on(:get, "/.well-known/lipford-dutch.json") { [ 200, link_fixture("valid/discovery/cairn-full.json") ] }
    transport.on(:post, "/api/link/v1/pair") { [ 201, link_fixture("valid/pair-response/cairn-issuer.json") ] }
    transport.on(:get, "/api/link/v1/connection") { [ 200, link_fixture("valid/connection/active.json") ] }

    post connect_connected_apps_path, params: { origin: PEER_ORIGIN, code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf",
      scopes: %w[previews:read events:read events:write], receives_push: "1" }
    assert_redirected_to connected_apps_path
    follow_redirect!
    assert_includes response.body, "Connected to Cairn at cairn.example.com"
    assert_includes response.body, "start projects"
    connection = LinkConnection.last
    assert_equal users(:owner), connection.created_by
    assert_equal LOCAL_ORIGIN, connection.local_origin
  end

  test "a failed connect is a sentence, not an error page" do
    sign_in_as users(:owner)
    fake_peer!(ip: "127.0.0.1")
    post connect_connected_apps_path, params: { origin: PEER_ORIGIN, code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf" }
    follow_redirect!
    assert_match(/Allow private addresses/, response.body)
    assert_equal 0, LinkConnection.count
  end

  test "pause, resume, share_deal_value, disconnect, forget and delete" do
    sign_in_as users(:owner)
    transport = fake_peer!
    connection = create_cairn_connection!

    patch pause_connected_app_path(connection)
    assert connection.reload.paused?
    assert_equal "owner", connection.status_reason

    peer = link_fixture("valid/connection/active.json")
    transport.on(:get, "/api/link/v1/connection") { [ 200, peer ] }
    patch resume_connected_app_path(connection)
    assert connection.reload.active?

    patch connected_app_path(connection), params: { link_connection: { share_deal_value: "1" } }
    assert connection.reload.share_deal_value?

    assert_enqueued_with(job: LinkPeerRevokeJob) { patch disconnect_connected_app_path(connection) }
    assert connection.reload.revoked?

    other = create_cairn_connection!.tap { |c| c.update_columns(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K") }
    patch forget_connected_app_path(other)
    assert other.reload.revoked?
    assert_nil other.inbound_token_digest

    get connected_apps_path
    assert_select "form[data-turbo-confirm*='The links disappear from their deals and companies. This cannot be undone.']"
    delete connected_app_path(other)
    assert_not LinkConnection.exists?(other.id)

    active = create_cairn_connection!.tap { |c| c.update_columns(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J0L") }
    delete connected_app_path(active)
    assert LinkConnection.exists?(active.id), "a live connection is disconnected before it can be deleted"
  end

  test "without an https address for this install, pairing says how to set one" do
    Rails.configuration.x.rapport_url = nil
    sign_in_as users(:owner)
    get connected_apps_path
    assert_includes response.body, "Set RAPPORT_URL"
    post pairing_codes_connected_apps_path, params: { scopes: %w[previews:read] }
    assert_redirected_to connected_apps_path
    assert_equal 0, LinkPairingCode.count
  end

  test "a connection paused by a restore says so" do
    sign_in_as users(:owner)
    create_cairn_connection!(status: "paused", status_reason: "restore")
    get connected_apps_path
    assert_includes response.body, "Paused after a restore"
    assert_includes response.body, "Resume"
  end
end
