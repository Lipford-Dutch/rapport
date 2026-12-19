require "test_helper"

# Link v1 SPEC §12 conformance: the pinned schemas, fixtures and Standard
# Webhooks vectors copied into this repository (no sibling checkout needed),
# plus every payload Rapport sends checked against its schema. With
# LINK_PROTOCOL_DIR (or a ../link-protocol checkout) the live repository's
# fixtures and vectors are run too, and the copies checked for drift.
class LinkContractTest < ActiveSupport::TestCase
  include LinkTestHelper

  VECTORS = LinkTestHelper::FIXTURES.join("signing/standard-webhooks-vectors.json")

  test "the vendored schemas and fixtures are pinned to the same link-protocol commit" do
    pinned = Rapport::Link::Contract.pinned_commit
    assert_match(/\A\h{40}\z/, pinned)
    assert_equal pinned, LinkTestHelper::FIXTURES.join("PINNED").read.strip
  end

  test "every valid fixture passes its schema and every invalid fixture fails" do
    checked = 0
    %w[valid invalid].each do |kind|
      Dir[LinkTestHelper::FIXTURES.join(kind, "*", "*.json")].sort.each do |path|
        schema = File.basename(File.dirname(path))
        errors = Rapport::Link::Contract.errors(schema, JSON.parse(File.read(path)))
        if kind == "valid"
          assert_empty errors, "#{path} should be valid"
        else
          assert_not_empty errors, "#{path} should be invalid"
        end
        checked += 1
      end
    end
    assert_operator checked, :>=, 100
  end

  test "every payload schema has at least one valid and one invalid fixture" do
    (Rapport::Link::Contract::NAMES).each do |name|
      assert Dir[LinkTestHelper::FIXTURES.join("valid", name, "*.json")].any?, "no valid fixture for #{name}"
      assert Dir[LinkTestHelper::FIXTURES.join("invalid", name, "*.json")].any?, "no invalid fixture for #{name}"
    end
  end

  test "every Standard Webhooks vector reproduces its signature and verdict at the vector's clock" do
    vectors = JSON.parse(VECTORS.read)["vectors"]
    assert_operator vectors.size, :>=, 15
    vectors.each { |vector| check_vector(vector) }
  end

  test "the upstream Standard Webhooks reference vector verifies" do
    vector = JSON.parse(VECTORS.read)["vectors"].find { |v| v["name"] == "standard-webhooks-reference" }
    assert_equal "v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=",
      Rapport::Link::Signature.sign(secret: "whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw", id: "msg_p5jXN8AQM9LWM0D4loKWxJek",
        timestamp: "1614265330", body: '{"test": 2432232314}')
    assert_nil verify(vector)
  end

  test "credentials and ids have the shapes the schemas require" do
    assert_match(/\Aldlink_[1-9A-HJ-NP-Za-km-z]{32,64}\z/, Rapport::Link::Tokens.token)
    assert_match(/\Aldpair_[1-9A-HJ-NP-Za-km-z]{16,32}\z/, Rapport::Link::Tokens.pairing_code)
    secret = Rapport::Link::Tokens.signing_secret
    assert_match(/\Awhsec_[A-Za-z0-9+\/]{32,88}={0,2}\z/, secret)
    assert_equal 32, Rapport::Link::Signature.key(secret).bytesize
    assert_match(/\Ainst_[0-9A-Z]{26}\z/, Rapport::Link::Tokens.instance_id)
    assert_match(/\Aconn_[0-9A-Z]{26}\z/, Rapport::Link::Tokens.connection_id)
    assert_match(/\Aevt_[0-9A-Z]{26}\z/, Rapport::Link::Tokens.event_id)
    assert_not_equal Rapport::Link::Tokens.event_id, Rapport::Link::Tokens.event_id
  end

  test "the instance id is made once and kept" do
    first = LinkIdentity.instance_id
    assert_equal first, LinkIdentity.instance_id
    assert_equal 1, LinkIdentity.count
  end

  test "connection documents Rapport serves match connection.schema.json in every state" do
    connection = create_cairn_connection!
    assert_conforms "connection", connection.to_link_document
    connection.pause!("restore")
    assert_conforms "connection", connection.to_link_document
    assert_equal "restore", connection.to_link_document[:status_reason]
    connection.revoke_by_peer!
    assert_conforms "connection", connection.to_link_document
    assert_equal "peer_revoked", connection.to_link_document[:status_reason]
  end

  test "errors Rapport serves match error.schema.json" do
    Rapport::Link::Error::STATUS.each_key do |code|
      assert_conforms "error", Rapport::Link::Error.new(code, "Line one\nline two", retry_after: (60 if code == "rate_limited")).to_document
    end
  end

  test "Rapport's deal events under the rapport-cairn profile match the profile schema" do
    connection = create_cairn_connection!
    deal = deals(:renewal)
    link_project!(connection, deal)

    owner = users(:owner)
    deal.move_to!(stages(:proposal), by: owner)
    deal.win!(by: owner)
    deal.reopen!(by: owner)
    deal.lose!(reason: "Budget", by: owner)

    types = connection.outbox_events.order(:id).pluck(:event_type)
    assert_includes types, "deal.stage_changed"
    assert_includes types, "deal.won"
    assert_includes types, "deal.lost"
    assert_includes types, "deal.reopened"
    connection.outbox_events.each { |event| assert_conforms "rapport-cairn-events", event.document }
  end

  test "Rapport's link events match the profile schema" do
    connection = create_cairn_connection!
    link = link_project!(connection, deals(:renewal))
    Rapport::Link::Outbox.record_link_change(link, "link.created", by: users(:owner))
    Rapport::Link::Links.detach!(link, by: users(:owner))
    assert_equal %w[link.created link.deleted], connection.outbox_events.order(:id).pluck(:event_type)
    connection.outbox_events.each { |event| assert_conforms "rapport-cairn-events", event.document }
  end

  test "timeline entries Rapport writes for Cairn events project to rapport-timeline-entry.schema.json" do
    connection = create_cairn_connection!
    deal = deals(:renewal)
    link_project!(connection, deal)
    event = cairn_event(deal)
    received = connection.received_events.create!(event_id: event["id"], event_type: event["type"], received_via: "push", body: JSON.generate(event))
    Rapport::Link::Inbound.process(received)

    activity = Activity.find_by!(link_event_id: event["id"])
    entry = {
      kind: activity.kind, system_entry: activity.system_entry, agent_name: activity.agent_name,
      subject: { type: activity.subject_type, id: activity.subject_id.to_s }, body: activity.body,
      url: activity.link_url, occurred_at: activity.occurred_at.utc.iso8601, link_event_id: activity.link_event_id
    }
    assert_conforms "rapport-timeline-entry", entry
    assert_equal link_fixture("valid/rapport-timeline-entry/todo-list-completed.json")["body"], activity.body
  end

  test "against a link-protocol checkout, its fixtures and vectors pass here too" do
    dir = ENV["LINK_PROTOCOL_DIR"].presence || Rails.root.join("../link-protocol").to_s
    skip "set LINK_PROTOCOL_DIR to a link-protocol checkout for the extended checks" unless File.file?(File.join(dir, "SPEC.md"))

    Dir[File.join(dir, "fixtures", "{valid,invalid}", "*", "*.json")].sort.each do |path|
      schema = File.basename(File.dirname(path))
      next unless Rapport::Link::Contract::NAMES.include?(schema)

      errors = Rapport::Link::Contract.errors(schema, JSON.parse(File.read(path)))
      path.include?("/valid/") ? assert_empty(errors, path) : assert_not_empty(errors, path)
    end
    JSON.parse(File.read(File.join(dir, "fixtures/signing/standard-webhooks-vectors.json")))["vectors"].each { |v| check_vector(v) }

    head = `git -C #{Shellwords.escape(dir)} rev-parse HEAD 2>/dev/null`.strip
    if head == Rapport::Link::Contract.pinned_commit
      Dir[File.join(dir, "schemas", "*.json")].each do |path|
        assert_equal File.read(path), File.read(File.join(Rapport::Link::Contract::DIR, File.basename(path))),
          "#{File.basename(path)} differs from the pinned copy"
      end
    end
  end

  private
    def assert_conforms(schema, document)
      document = JSON.parse(JSON.generate(document))
      assert_empty Rapport::Link::Contract.errors(schema, document), "#{schema}: #{JSON.pretty_generate(document)}"
    end

    def verify(vector)
      headers = vector["headers"]
      Rapport::Link::Signature.verify(secret: vector["secret"], id: headers["webhook-id"], timestamp: headers["webhook-timestamp"],
        signature: headers["webhook-signature"], body: vector["body"], now: vector["now"])
    end

    def check_vector(vector)
      headers = vector["headers"]
      assert_equal vector["expected_signature"],
        Rapport::Link::Signature.sign(secret: vector["secret"], id: headers["webhook-id"], timestamp: headers["webhook-timestamp"], body: vector["body"]),
        "#{vector['name']}: signature"
      expected = vector.dig("expect", "reason")
      if expected
        assert_equal expected, verify(vector), "#{vector['name']}: verdict"
      else
        assert_nil verify(vector), "#{vector['name']}: verdict"
      end
      if vector["body_schema"] && vector.dig("expect", "valid")
        assert_empty Rapport::Link::Contract.errors(vector["body_schema"], JSON.parse(vector["body"])), "#{vector['name']}: body"
      end
    end
end
