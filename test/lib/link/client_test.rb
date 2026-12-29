require "test_helper"
require "socket"

# Link v1 SPEC §3: origin-only addresses, the SSRF guard after DNS, no
# redirects, no environment proxies, timeouts and a 1 MiB response cap.
class LinkClientTest < ActiveSupport::TestCase
  include LinkTestHelper

  test "origins are scheme, host and port only, https except loopback development hosts" do
    normalize = ->(value, **opts) { Rapport::Link::Origin.normalize!(value, **opts) }
    assert_equal "https://cairn.example.com", normalize.("  HTTPS://Cairn.Example.com/ ")
    assert_equal "https://cairn.example.com", normalize.("https://cairn.example.com:443")
    assert_equal "https://cairn.example.com:8443", normalize.("https://cairn.example.com:8443")
    assert_equal "http://localhost:3001", normalize.("http://localhost:3001")
    assert_equal "http://127.0.0.1:3001", normalize.("http://127.0.0.1:3001")

    [ "http://cairn.example.com", "https://cairn.example.com/projects", "https://user:pw@cairn.example.com",
      "https://cairn.example.com?x=1", "https://cairn.example.com#top", "ftp://cairn.example.com", "", "cairn.example.com",
      "http://192.168.1.5" ].each do |bad|
      assert_raises(Rapport::Link::Origin::Invalid, bad) { normalize.(bad) }
    end
    assert_equal "http://100.101.102.103:3001", normalize.("http://100.101.102.103:3001", server: true)
    assert_raises(Rapport::Link::Origin::Invalid) { normalize.("http://100.101.102.103:3001/x", server: true) }

    assert Rapport::Link::Origin.same?("https://cairn.example.com/projects/3", "https://cairn.example.com")
    assert_not Rapport::Link::Origin.same?("https://cairn.example.com.evil.test/projects/3", "https://cairn.example.com")
    assert_not Rapport::Link::Origin.same?("https://evil.test/https://cairn.example.com", "https://cairn.example.com")
    assert_not Rapport::Link::Origin.same?("http://cairn.example.com/projects/3", "https://cairn.example.com")
  end

  test "loopback, private, link-local, metadata, CGNAT, multicast and unspecified addresses are refused after DNS" do
    transport = fake_peer!
    %w[127.0.0.1 10.1.2.3 172.16.0.9 192.168.1.20 100.100.1.1 224.0.0.1 0.0.0.0 ::1 fd00::1].each do |ip|
      Rapport::Link::Client.resolver = ->(_host) { [ ip ] }
      error = assert_raises(Rapport::Link::Client::Failure, ip) do
        Rapport::Link::Client.call(:get, "https://cairn.example.com", "/.well-known/lipford-dutch.json", allow_private: false)
      end
      assert_equal :blocked, error.kind
      assert_match(/allow private addresses/i, error.message)
    end
    assert_empty transport.requests, "no request may leave for a blocked address"
  end

  test "a host resolving to both a public and a private address is refused (no partial pass)" do
    fake_peer!
    Rapport::Link::Client.resolver = ->(_host) { [ "93.184.216.34", "10.0.0.5" ] }
    assert_raises(Rapport::Link::Client::Failure) do
      Rapport::Link::Client.call(:get, "https://cairn.example.com", "/x", allow_private: false)
    end
  end

  test "the connection is pinned to the checked IP and allow_private lets a private address through" do
    transport = fake_peer!(ip: "10.0.0.7")
    transport.on(:get, "/.well-known/lipford-dutch.json") { [ 200, link_fixture("valid/discovery/cairn-full.json") ] }
    response = Rapport::Link::Client.call(:get, "http://cairn.lan:3001", "/.well-known/lipford-dutch.json", allow_private: true)
    assert_equal 200, response.status
    assert_equal "10.0.0.7", transport.requests.last[:ip]
  end

  test "link-local and metadata addresses are refused either way, and allowing private addresses is not suggested" do
    transport = fake_peer!
    [ %w[169.254.169.254], %w[fe80::1], %w[::ffff:169.254.169.254], %w[100.100.100.200], %w[fd00:ec2::254], %w[64:ff9b::a9fe:a9fe],
      %w[10.0.0.5 169.254.169.254], [] ].product([ false, true ]).each do |ips, allow_private|
      Rapport::Link::Client.resolver = ->(_host) { ips }
      error = assert_raises(Rapport::Link::Client::Failure, ips.inspect) do
        Rapport::Link::Client.call(:get, "http://cairn.lan:3001", "/.well-known/lipford-dutch.json", allow_private: allow_private)
      end
      assert_equal :blocked, error.kind
      assert_no_match(/allow private addresses/i, error.message, ips.inspect)
    end
    assert_empty transport.requests
  end

  test "a redirect is never followed" do
    transport = fake_peer!
    transport.on(:get, "/api/link/v1/connection") { [ 302, "", { "location" => "http://169.254.169.254/latest/meta-data" } ] }
    error = assert_raises(Rapport::Link::Client::Failure) do
      Rapport::Link::Client.call(:get, "https://cairn.example.com", "/api/link/v1/connection", allow_private: false)
    end
    assert_equal :redirect, error.kind
    assert_equal 1, transport.requests.size
  end

  test "the real transport ignores proxy variables, does not follow redirects and caps the body at 1 MiB" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    answers = [
      "HTTP/1.1 301 Moved Permanently\r\nLocation: http://127.0.0.1:#{port}/elsewhere\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
      "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{2.megabytes}\r\nConnection: close\r\n\r\n#{'x' * 2.megabytes}",
      "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
    ]
    seen = []
    thread = Thread.new do
      answers.each do |answer|
        client = server.accept
        request_line = client.gets
        seen << request_line
        while (line = client.gets) && line != "\r\n"; end
        client.write(answer) rescue nil
        client.close
      end
    end

    previous = ENV.to_h.slice("HTTP_PROXY", "http_proxy")
    ENV["HTTP_PROXY"] = ENV["http_proxy"] = "http://203.0.113.1:9"
    base = "http://127.0.0.1:#{port}"

    redirect = assert_raises(Rapport::Link::Client::Failure) { Rapport::Link::Client.call(:get, base, "/first", allow_private: true, timeout: 3) }
    assert_equal :redirect, redirect.kind
    large = assert_raises(Rapport::Link::Client::Failure) { Rapport::Link::Client.call(:get, base, "/large", allow_private: true, timeout: 3) }
    assert_equal :too_large, large.kind
    ok = Rapport::Link::Client.call(:get, base, "/ok", allow_private: true, timeout: 3)
    assert_equal 200, ok.status
    assert_equal [ "GET /first HTTP/1.1\r\n", "GET /large HTTP/1.1\r\n", "GET /ok HTTP/1.1\r\n" ], seen,
      "every request went straight to the pinned address, not through the proxy, and /elsewhere was never asked for"
  ensure
    ENV.delete("HTTP_PROXY")
    ENV.delete("http_proxy")
    previous&.each { |k, v| ENV[k] = v }
    thread&.join(2)
    server&.close
  end

  test "an unreachable app is a network failure, a slow one a timeout" do
    transport = fake_peer!
    transport.on(:get, "/slow") { raise Net::ReadTimeout }
    error = assert_raises(Rapport::Link::Client::Failure) do
      Rapport::Link::Client.call(:get, "https://cairn.example.com", "/slow", allow_private: false, timeout: 3)
    end
    assert_equal :timeout, error.kind
    assert_equal 3, transport.requests.last[:timeout]

    error = assert_raises(Rapport::Link::Client::Failure) do
      Rapport::Link::Client.call(:get, "https://cairn.example.com", "/nothing-here", allow_private: false)
    end
    assert_equal :network, error.kind
  end

  test "credentials are encrypted at rest and the inbound token kept only as a digest" do
    connection = create_cairn_connection!
    raw = LinkConnection.connection.select_one("SELECT * FROM link_connections WHERE id = #{connection.id}")
    raw.each_value { |value| assert_not_includes value.to_s, connection.test_token }
    raw.each_value { |value| assert_not_includes value.to_s, connection.test_secret }
    assert_equal Digest::SHA256.hexdigest(connection.test_token), raw["inbound_token_digest"]
    assert_equal connection.test_secret, connection.reload.inbound_signing_secret
    assert_match(/\Aldlink_/, connection.outbound_token)
    assert_equal connection, LinkConnection.authenticate(connection.test_token)
    assert_nil LinkConnection.authenticate("ldlink_#{'1' * 44}")
    assert_nil Rapport::Link::Vault.decrypt("not-a-ciphertext")
  end
end
