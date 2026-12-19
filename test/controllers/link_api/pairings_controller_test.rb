require "test_helper"

# Link v1 SPEC §5: pairing as the issuer (POST /api/link/v1/pair) and as the
# initiator (the owner pastes another app's origin and code).
class LinkApi::PairingsControllerTest < ActionDispatch::IntegrationTest
  include LinkTestHelper

  setup { LinkApi::PairingsController::RATE_STORE.clear }

  def mint(allow_private: false, scopes: %w[previews:read events:read events:write])
    LinkPairingCode.mint!(scopes: scopes, allow_private: allow_private, receives_push: true,
      local_origin: LOCAL_ORIGIN, by: users(:owner))
  end

  def pair_request(code)
    request = link_fixture("valid/pair-request/rapport-to-cairn.json")
    request["code"] = code
    request["peer"] = { "app" => "cairn", "version" => "0.5.0", "instance_id" => PEER_INSTANCE,
                        "origin" => PEER_ORIGIN, "receives_push" => true }
    request
  end

  def post_pair(body)
    post "/api/link/v1/pair", params: body.is_a?(String) ? body : JSON.generate(body), headers: { "Content-Type" => "application/json" }
  end

  test "a valid code pairs once: 201 with the issuer's credentials, stored as digest and ciphertext" do
    code = mint
    request = pair_request(code.code)

    assert_difference "LinkConnection.count", 1 do
      post_pair request
    end
    assert_response :created
    reply = JSON.parse(response.body)
    assert_empty Rapport::Link::Contract.errors("pair-response", reply)
    assert_equal "rapport", reply.dig("peer", "app")
    assert_equal LOCAL_ORIGIN, reply.dig("peer", "origin")
    assert_equal LinkIdentity.instance_id, reply.dig("peer", "instance_id")
    assert_equal %w[previews:read events:read events:write], reply["scopes"]

    connection = LinkConnection.last
    assert connection.active?
    assert_equal "issuer", connection.role
    assert_equal reply["connection_id"], connection.public_id
    assert_equal Digest::SHA256.hexdigest(reply.dig("credentials", "token")), connection.inbound_token_digest
    assert_equal reply.dig("credentials", "signing_secret"), connection.inbound_signing_secret
    assert_equal request.dig("credentials", "token"), connection.outbound_token
    assert_equal request["scopes"], connection.scopes_granted_by_peer
    assert_not_nil code.reload.used_at

    # One use only.
    post_pair request
    assert_link_error "pairing_code_invalid", :bad_request
  end

  test "every code failure answers the same pairing_code_invalid" do
    expired = mint
    expired.update_columns(expires_at: 1.minute.ago)
    used = mint
    used.consume!
    unknown = Rapport::Link::Tokens.pairing_code

    [ expired.code, used.code, unknown ].each do |code|
      post_pair pair_request(code)
      assert_link_error "pairing_code_invalid", :bad_request
      assert_equal "That pairing code is not valid. Ask the other app's owner for a new one.", JSON.parse(response.body).dig("error", "message")
    end
    assert_equal 0, LinkConnection.count
  end

  test "five wrong attempts against a code void it" do
    code = mint
    lookup = code.code.delete_prefix("ldpair_")[0, 8]
    5.times do
      wrong = "ldpair_#{lookup}#{'z' * 16}"
      post_pair pair_request(wrong)
      assert_link_error "pairing_code_invalid", :bad_request
    end
    assert_not_nil code.reload.voided_at
    post_pair pair_request(code.code)
    assert_link_error "pairing_code_invalid", :bad_request
  end

  test "the pairing endpoint allows 10 attempts a minute from one address" do
    10.times { post_pair pair_request(Rapport::Link::Tokens.pairing_code) }
    post_pair pair_request(Rapport::Link::Tokens.pairing_code)
    assert_link_error "rate_limited", :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
  end

  test "self-pairing and a second connection to the same install are refused without spending the code" do
    code = mint
    request = pair_request(code.code)
    request["peer"]["instance_id"] = LinkIdentity.instance_id
    post_pair request
    assert_link_error "invalid_request", :bad_request
    assert_nil code.reload.used_at

    create_cairn_connection!
    post_pair pair_request(code.code)
    assert_link_error "invalid_request", :bad_request
    assert_nil code.reload.used_at
  end

  test "a server_origin or development origin needs allow_private on the code" do
    code = mint
    request = pair_request(code.code)
    request["peer"]["server_origin"] = "http://100.101.102.103:3001"
    post_pair request
    assert_link_error "address_not_allowed", :forbidden

    request = pair_request(code.code)
    request["peer"]["origin"] = "http://localhost:3001"
    post_pair request
    assert_link_error "address_not_allowed", :forbidden

    allowed = mint(allow_private: true)
    request = pair_request(allowed.code)
    request["peer"]["server_origin"] = "http://100.101.102.103:3001"
    post_pair request
    assert_response :created
    assert_equal "http://100.101.102.103:3001", LinkConnection.last.peer_server_origin
  end

  test "bodies that do not match the schema, another protocol, or over 1 MiB are refused" do
    code = mint
    post_pair pair_request(code.code).merge("protocol" => "link/v2")
    assert_link_error "protocol_unsupported", :bad_request

    post_pair pair_request(code.code).except("credentials")
    assert_link_error "invalid_request", :bad_request

    post_pair "{not json"
    assert_link_error "invalid_request", :bad_request

    post_pair JSON.generate(pair_request(code.code).merge("padding" => "x" * (1.megabyte + 10)))
    assert_link_error "invalid_request", 413
    assert_nil code.reload.used_at
  end

  # ----------------------------------------------------------- initiator

  def fake_issuer!(transport, reply_status: 201)
    transport.on(:get, "/.well-known/lipford-dutch.json") { [ 200, link_fixture("valid/discovery/cairn-full.json") ] }
    transport.on(:post, "/api/link/v1/pair") do |request|
      sent = JSON.parse(request.body)
      reply = link_fixture("valid/pair-response/cairn-issuer.json")
      [ reply_status, reply_status == 201 ? reply : { error: { code: "pairing_code_invalid", message: "No." } } ].tap { @sent_pair = sent }
    end
    transport.on(:get, "/api/link/v1/connection") do |request|
      @confirm_auth = request["Authorization"]
      [ 200, link_fixture("valid/connection/active.json") ]
    end
  end

  test "the owner pairs with another app by its address and code" do
    transport = fake_peer!
    fake_issuer!(transport)

    connection = Rapport::Link::Pairing.initiate!(
      origin: "https://cairn.example.com/", code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf", scopes: %w[previews:read events:read events:write],
      allow_private: false, receives_push: true, local_origin: LOCAL_ORIGIN, by: users(:owner)
    )

    assert_empty Rapport::Link::Contract.errors("pair-request", @sent_pair), "the pair request Rapport sends must match pair-request.schema.json"
    assert_equal "rapport", @sent_pair.dig("peer", "app")
    assert_equal LOCAL_ORIGIN, @sent_pair.dig("peer", "origin")
    reply = link_fixture("valid/pair-response/cairn-issuer.json")

    assert connection.active?
    assert_equal "initiator", connection.role
    assert_equal reply.dig("peer", "instance_id"), connection.peer_instance_id
    assert_equal reply.dig("credentials", "token"), connection.outbound_token
    assert_equal reply.dig("credentials", "signing_secret"), connection.outbound_signing_secret
    assert_equal Digest::SHA256.hexdigest(@sent_pair.dig("credentials", "token")), connection.inbound_token_digest
    assert_equal @sent_pair.dig("credentials", "signing_secret"), connection.inbound_signing_secret
    assert_includes connection.scopes_granted_by_peer, "projects:write"
    assert_equal "Bearer #{reply.dig('credentials', 'token')}", @confirm_auth, "the new connection is confirmed with GET /connection"
  end

  test "pairing fails with a sentence when the app refuses, is not link/v1, or is on a private address" do
    transport = fake_peer!
    fake_issuer!(transport, reply_status: 400)
    error = assert_raises(Rapport::Link::Pairing::Failed) do
      Rapport::Link::Pairing.initiate!(origin: PEER_ORIGIN, code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf", scopes: [], allow_private: false,
        receives_push: true, local_origin: LOCAL_ORIGIN)
    end
    assert_match(/did not accept that pairing code/, error.message)
    assert_equal 0, LinkConnection.count

    transport.on(:get, "/.well-known/lipford-dutch.json") { [ 200, { protocol: "link/v2", app: "cairn", version: "1.0.0", endpoints: { link: "/api/link/v1" } } ] }
    error = assert_raises(Rapport::Link::Pairing::Failed) do
      Rapport::Link::Pairing.initiate!(origin: PEER_ORIGIN, code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf", scopes: [], allow_private: false,
        receives_push: true, local_origin: LOCAL_ORIGIN)
    end
    assert_match(/does not speak link\/v1/, error.message)

    Rapport::Link::Client.resolver = ->(_host) { [ "192.168.1.9" ] }
    error = assert_raises(Rapport::Link::Pairing::Failed) do
      Rapport::Link::Pairing.initiate!(origin: PEER_ORIGIN, code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf", scopes: [], allow_private: false,
        receives_push: true, local_origin: LOCAL_ORIGIN)
    end
    assert_match(/Allow private addresses/, error.message)

    error = assert_raises(Rapport::Link::Pairing::Failed) do
      Rapport::Link::Pairing.initiate!(origin: "http://localhost:3001", code: "ldpair_7Ky2mQ9pRt4vXw8zBn3cDf", scopes: [], allow_private: false,
        receives_push: true, local_origin: LOCAL_ORIGIN)
    end
    assert_match(/development address/, error.message)
  end
end
