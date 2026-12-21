require "test_helper"
require "socket"

class WebhooksLibTest < ActiveSupport::TestCase
  test "Address blocks loopback, private, link-local, metadata, and IPv4-mapped IPv6 addresses" do
    blocked = %w[
      127.0.0.1
      127.0.0.5
      10.0.0.1
      172.16.5.4
      192.168.1.10
      169.254.169.254
      100.64.0.1
      0.0.0.0
      ::1
      fc00::1
      fe80::1
      ::ffff:127.0.0.1
      ::ffff:169.254.169.254
    ]

    blocked.each do |ip|
      assert Rapport::Webhooks::Address.blocked_ip?(ip), "Expected #{ip} to be blocked"
    end

    assert_not Rapport::Webhooks::Address.blocked_ip?("93.184.216.34")
    assert_not Rapport::Webhooks::Address.blocked_ip?("2606:2800:220:1:248:1893:25c8:1946")
  end

  test "Address rejects invalid schemes, userinfo, and private DNS resolutions unless allow_local is set" do
    assert_raises(Rapport::Webhooks::Address::InvalidUrl) { Rapport::Webhooks::Address.parse!("ftp://example.com/hook") }
    assert_raises(Rapport::Webhooks::Address::InvalidUrl) { Rapport::Webhooks::Address.parse!("https://user:pass@example.com/hook") }

    assert_raises(Rapport::Webhooks::Address::BlockedAddress) do
      Rapport::Webhooks::Address.resolve_and_validate!(
        "https://internal.example.test/hook",
        allow_local: false,
        resolver: ->(_host) { [ "127.0.0.1" ] }
      )
    end

    uri, pinned = Rapport::Webhooks::Address.resolve_and_validate!(
      "http://127.0.0.1:9999/hook",
      allow_local: true
    )
    assert_equal "127.0.0.1", pinned
    assert_equal 9999, uri.port

    uri2, pinned2 = Rapport::Webhooks::Address.resolve_and_validate!(
      "https://hooks.example.test/receive",
      allow_local: false,
      resolver: ->(_host) { [ "93.184.216.34" ] }
    )
    assert_equal "93.184.216.34", pinned2
    assert_equal "hooks.example.test", uri2.host
  end

  test "Signer produces valid Standard Webhooks and X-Rapport-Signature-256 headers" do
    secret = Rapport::Webhooks::Signer.generate_secret
    assert secret.start_with?("whsec_")

    body = '{"hello":"world"}'
    ts = 1_733_800_000
    headers = Rapport::Webhooks::Signer.headers_for(
      secret: secret,
      event_id: "evt_123",
      event_type: "deal.won",
      body: body,
      timestamp: ts
    )

    assert_equal "evt_123", headers["webhook-id"]
    assert_equal ts.to_s, headers["webhook-timestamp"]
    assert headers["webhook-signature"].start_with?("v1,")
    assert headers["X-Rapport-Signature-256"].start_with?("sha256=")
    assert_equal "deal.won", headers["X-Rapport-Event"]

    # Independently verify Standard Webhooks v1 signature
    raw_key = Base64.decode64(secret.delete_prefix("whsec_"))
    expected_b64 = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", raw_key, "evt_123.#{ts}.#{body}"))
    assert_equal "v1,#{expected_b64}", headers["webhook-signature"]

    # Independently verify X-Rapport-Signature-256
    assert Rapport::Webhooks::Signer.verify_inbound(
      secret: secret,
      body: body,
      signature: headers["X-Rapport-Signature-256"],
      timestamp: ts.to_s,
      now: ts
    )
    assert_not Rapport::Webhooks::Signer.verify_inbound(
      secret: secret, body: body, signature: headers["X-Rapport-Signature-256"], timestamp: ts.to_s
    ), "the same signature is refused once its timestamp is old"
  end

  test "Delivery posts signed JSON, caps response body at 4 KB, and does not follow redirects" do
    captured = {}
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]

    thread = Thread.new do
      2.times do
        client = server.accept
        request_line = client.gets
        headers = {}
        while (line = client.gets) && line != "\r\n"
          k, v = line.split(":", 2)
          headers[k.downcase] = v.strip
        end
        length = headers["content-length"].to_i
        body = length > 0 ? client.read(length) : ""

        if request_line.include?("/ok")
          captured[:headers] = headers
          captured[:body] = body
          large_body = "A" * 10_000
          client.write("HTTP/1.1 200 OK\r\nContent-Length: #{large_body.bytesize}\r\nConnection: close\r\n\r\n#{large_body}")
        else
          client.write("HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:#{port}/ok\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        end
        client.close
      end
    ensure
      server.close
    end

    webhook = Webhook.create!(name: "Local Test", url: "http://127.0.0.1:#{port}/ok", event_types: [ "*" ])
    delivery = webhook.deliveries.create!(event_id: "evt_local_1", event_type: "webhook.ping", payload: { ok: true })

    result = Rapport::Webhooks::Delivery.deliver(webhook: webhook, delivery: delivery, allow_local: true)
    assert result.success
    assert_equal 200, result.status_code
    assert_equal Rapport::Webhooks::Delivery::MAX_RESPONSE_BYTES, result.response_body.bytesize
    assert_equal "evt_local_1", captured[:headers]["webhook-id"]
    assert captured[:headers]["webhook-signature"].start_with?("v1,")
    assert captured[:headers]["x-rapport-signature-256"].start_with?("sha256=")

    # Redirect must NOT be followed; treated as failure with 302
    webhook.update!(url: "http://127.0.0.1:#{port}/redirect")
    redirect_result = Rapport::Webhooks::Delivery.deliver(webhook: webhook, delivery: delivery, allow_local: true)
    assert_not redirect_result.success
    assert_equal 302, redirect_result.status_code

    thread.join(5)
  end
end
