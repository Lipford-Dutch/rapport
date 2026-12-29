require "test_helper"

# Ranges that tunnel or translate to an IPv4 address, and DNS failures that
# deserve a retry rather than a final failure.
class WebhookAddressRangesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  Address = Rapport::Webhooks::Address

  {
    "NAT64 64:ff9b::/96" => "64:ff9b::7f00:1",
    "6to4 2002::/16" => "2002:7f00:1::1",
    "IPv4-compatible ::a.b.c.d" => "::127.0.0.1",
    "IPv4-compatible public ::a.b.c.d" => "::93.184.216.34",
    "6to4 relay anycast 192.88.99.0/24" => "192.88.99.1",
    "discard-only 100::/64" => "100::1",
    "local-use NAT64 64:ff9b:1::/48" => "64:ff9b:1::7f00:1",
    "IPv4-translated ::ffff:0:a.b.c.d" => "::ffff:0:127.0.0.1",
    "Teredo 2001::/32" => "2001:0:4136:e378:8000:63bf:3fff:fdd2",
    "site-local fec0::/10" => "fec0::1"
  }.each do |name, ip|
    test "blocks #{name}" do
      assert Address.blocked_ip?(ip), "Expected #{ip} to be blocked"
    end
  end

  # What a cloud machine answers with its own credentials, by every address
  # that reaches it. Allowing private addresses never opens these.
  METADATA = %w[
    169.254.169.254 169.254.170.2 169.254.170.23 100.100.100.200 192.0.0.192 168.63.129.16
    fd00:ec2::254 fd00:ec2::23 fd20:ce::254 fe80::a9fe:a9fe fe80::1%eth0
    ::ffff:169.254.169.254 ::ffff:100.100.100.200 ::169.254.169.254 ::ffff:0:169.254.169.254
    64:ff9b::a9fe:a9fe 64:ff9b:1::a9fe:a9fe 2002:a9fe:a9fe::1 2001:0:a9fe:a9fe::1
  ].freeze

  test "cloud metadata and link-local addresses are refused even when local ones are allowed" do
    METADATA.each do |ip|
      [ false, true ].each do |allow_local|
        assert_raises(Address::BlockedAddress, "#{ip}, allow_local: #{allow_local}") do
          Address.resolve_and_validate!("http://inside.example/hook", allow_local: allow_local, resolver: ->(_) { [ ip ] })
        end
      end
    end
    assert_raises(Address::BlockedAddress) { Address.resolve_and_validate!("http://169.254.169.254/latest/", allow_local: true) }
    assert_raises(Address::BlockedAddress) { Address.resolve_and_validate!("http://[fd00:ec2::254]/latest/", allow_local: true) }
  end

  test "the IPv4-compatible form of any address is refused in both modes, and ::1 stays local" do
    %w[100.100.100.200 192.0.0.192 168.63.129.16 169.254.169.254 10.0.0.5 93.184.216.34].each do |ip|
      compatible = IPAddr.new("::#{ip}")
      assert_equal IPAddr.new(ip).to_i, compatible.to_i
      assert Address.blocked_ip?(compatible, allow_local: true), "#{compatible} with local addresses allowed"
      assert Address.blocked_ip?(compatible), "#{compatible} by default"
    end
    assert_not Address.blocked_ip?("::1", allow_local: true)
    assert Address.blocked_ip?("::1")
  end

  test "one metadata address among a host's addresses refuses the host" do
    assert_raises(Address::BlockedAddress) do
      Address.resolve_and_validate!("http://inside.example/hook", allow_local: true, resolver: ->(_) { [ "10.0.0.5", "169.254.169.254" ] })
    end
  end

  test "allowing local addresses still opens loopback, private and Tailscale ones" do
    %w[127.0.0.1 ::1 10.0.0.5 172.17.0.2 192.168.1.10 100.64.0.1 100.100.100.201 fd7a:115c:a1e0::1 ::ffff:10.0.0.5 93.184.216.34].each do |ip|
      _uri, pinned = Address.resolve_and_validate!("http://inside.example/hook", allow_local: true, resolver: ->(_) { [ ip ] })
      assert_equal IPAddr.new(ip), IPAddr.new(pinned)
    end
  end

  test "ordinary public addresses still pass" do
    assert_not Address.blocked_ip?("2001:4860:4860::8888")
    assert_not Address.blocked_ip?("93.184.216.34")
    assert_not Address.blocked_ip?("2606:2800:220:1:248:1893:25c8:1946")
    assert_not Address.blocked_ip?("192.88.100.1")
  end

  test "a host that does not resolve raises its own error; a blocked one stays blocked" do
    assert_raises(Address::UnresolvableHost) do
      Address.resolve_and_validate!("https://nowhere.example/hook", allow_local: false, resolver: ->(_) { [] })
    end
    error = assert_raises(Address::BlockedAddress) do
      Address.resolve_and_validate!("https://inside.example/hook", allow_local: false, resolver: ->(_) { [ "10.0.0.1" ] })
    end
    assert_not_kind_of Address::UnresolvableHost, error
  end

  test "the delivery job retries a host that does not resolve with the normal backoff" do
    webhook = Webhook.create!(name: "DNS hiccup", url: "https://nowhere.invalid/hook", event_types: [ "*" ])
    delivery = webhook.deliveries.create!(event_id: "evt_dns_1", event_type: "webhook.ping", payload: { ok: true })

    original = Address.method(:resolve_ips)
    Address.define_singleton_method(:resolve_ips) { |*, **| [] }
    begin
      assert_enqueued_with(job: DeliverWebhookJob) { DeliverWebhookJob.perform_now(delivery.id) }
    ensure
      Address.define_singleton_method(:resolve_ips, original)
    end

    delivery.reload
    assert_equal "failed", delivery.status
    assert_equal 1, delivery.attempt_count
    assert_match(/could not resolve host/i, delivery.error_message)
  end
end
