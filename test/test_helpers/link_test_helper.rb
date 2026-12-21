# Helpers for Link v1 tests: a fake peer app behind Rapport::Link::Client
# (the address guard still runs, against a resolver that answers a public
# IP), a paired Cairn connection, and signed Cairn events.
module LinkTestHelper
  PEER_ORIGIN = "https://cairn.example.com".freeze
  LOCAL_ORIGIN = "https://crm.example.com".freeze
  PEER_INSTANCE = "inst_01JF8Z3K4M5N6P7Q8R9S0T1V2W".freeze
  PUBLIC_IP = "93.184.216.34".freeze
  FIXTURES = Rails.root.join("test/fixtures/files/link_v1")

  # Records each request and answers from handlers registered by method and
  # path: handler.call(request, uri) returns [status, body, headers] or raises.
  class FakeTransport
    attr_reader :requests

    def initialize
      @routes = {}
      @requests = []
    end

    def on(method, path, &handler)
      @routes[[ method.to_s.upcase, path ]] = handler
      self
    end

    def call(uri:, ip:, request:, timeout:)
      @requests << { method: request.method, path: uri.path, query: uri.query, uri: uri, ip: ip, timeout: timeout,
                     headers: request.each_header.to_h, body: request.body }
      handler = @routes[[ request.method, uri.path ]]
      raise Errno::ECONNREFUSED, "no fake route for #{request.method} #{uri.path}" unless handler

      status, body, headers = handler.call(request, uri)
      Rapport::Link::Client::Response.new(status: status, headers: headers || {},
        body: body.is_a?(String) ? body : JSON.generate(body))
    end

    def requests_to(path)
      @requests.select { |r| r[:path] == path }
    end
  end

  def self.included(base)
    base.teardown { Rapport::Link::Client.reset! }
  end

  def fake_peer!(ip: PUBLIC_IP)
    transport = FakeTransport.new
    Rapport::Link::Client.transport = transport
    Rapport::Link::Client.resolver = ->(_host) { [ ip ] }
    transport
  end

  def link_fixture(*parts)
    JSON.parse(FIXTURES.join(*parts).read)
  end

  # A paired Cairn connection as Rapport stores it. Returns the record with
  # the plain inbound token and secret (what Cairn would present and sign
  # with) set as singleton readers for the test.
  def create_cairn_connection!(status: "active", status_reason: nil, receives_push: true,
                               granted_by_peer: %w[previews:read events:read events:write projects:write],
                               granted_to_peer: %w[previews:read events:read events:write], share_deal_value: false)
    token = Rapport::Link::Tokens.token
    secret = Rapport::Link::Tokens.signing_secret
    connection = LinkConnection.create!(
      public_id: Rapport::Link::Tokens.connection_id, role: "initiator",
      peer_app: "cairn", peer_version: "0.5.0", peer_instance_id: PEER_INSTANCE,
      peer_origin: PEER_ORIGIN, peer_receives_push: receives_push, local_origin: LOCAL_ORIGIN,
      status: status, status_reason: status_reason, paused_at: (Time.current if status == "paused"),
      revoked_at: (Time.current if status == "revoked"),
      inbound_token: token, inbound_signing_secret: secret,
      outbound_token: Rapport::Link::Tokens.token, outbound_signing_secret: Rapport::Link::Tokens.signing_secret,
      scopes_granted_by_peer: granted_by_peer, scopes_granted_to_peer: granted_to_peer, share_deal_value: share_deal_value
    )
    connection.define_singleton_method(:test_token) { token }
    connection.define_singleton_method(:test_secret) { secret }
    connection
  end

  def link_project!(connection, subject, id: "3", title: "Website rebuild")
    LinkedRecord.create!(link_connection: connection, subject: subject, remote_app: "cairn", remote_type: "project",
      remote_id: id, remote_url: "#{PEER_ORIGIN}/projects/#{id}", remote_title: title)
  end

  def deal_ref(record)
    type = record.class.name.downcase
    path = type == "company" ? "/companies/#{record.id}" : "/deals/#{record.id}"
    { "app" => "rapport", "type" => type, "id" => record.id.to_s, "url" => "#{LOCAL_ORIGIN}#{path}", "title" => record.name }
  end

  def cairn_project(id = "3", name = "Website rebuild")
    { "id" => id, "name" => name, "url" => "#{PEER_ORIGIN}/projects/#{id}" }
  end

  # A Cairn event under the rapport-cairn profile, linked to deal.
  def cairn_event(deal, type: "todo_list.completed", id: Rapport::Link::Tokens.event_id, cause: nil,
                  occurred_at: "2026-12-28T17:30:00Z", data: nil, subject: nil)
    project = cairn_project
    subject ||= if type == "todo_list.completed"
      { "app" => "cairn", "type" => "todo_list", "id" => "31", "url" => "#{PEER_ORIGIN}/projects/3/todo_lists/31", "title" => "Launch checklist" }
    else
      { "app" => "cairn", "type" => "project", "id" => "3", "url" => project["url"], "title" => project["name"] }
    end
    data ||= case type
    when "todo_list.completed"
      { "project" => project, "todo_list" => { "id" => "31", "name" => "Launch checklist", "url" => subject["url"] },
        "progress" => { "done" => 12, "total" => 18 } }
    when "project.created" then { "project" => project, "template" => { "id" => "7", "name" => "Client onboarding" } }
    when "hill_chart.milestone" then { "project" => project, "milestone" => "done", "position" => 100 }
    when "link.created", "link.deleted" then {}
    else { "project" => project }
    end
    {
      "protocol" => "link/v1", "id" => id, "type" => type, "occurred_at" => occurred_at,
      "source" => { "app" => "cairn", "instance_id" => PEER_INSTANCE },
      "subject" => subject, "actor" => { "kind" => "person", "name" => "Sam Rivera" },
      "links" => [ deal_ref(deal) ], "cause" => cause, "data" => data
    }
  end

  def signed_push_headers(connection, body, id:, timestamp: Time.now.to_i, secret: connection.test_secret)
    Rapport::Link::Signature.headers(secret: secret, id: id, body: body, timestamp: timestamp).merge(
      "Authorization" => "Bearer #{connection.test_token}", "Content-Type" => "application/json"
    )
  end

  def bearer(connection)
    { "Authorization" => "Bearer #{connection.test_token}", "Content-Type" => "application/json" }
  end

  def assert_link_error(code, status = nil)
    assert_response status if status
    body = JSON.parse(response.body)
    assert_equal code, body.dig("error", "code"), "expected #{code}, got #{response.body}"
    assert Rapport::Link::Contract.valid?("error", body), "error body must match error.schema.json: #{response.body}"
  end
end
