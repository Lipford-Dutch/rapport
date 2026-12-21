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
    "discard-only 100::/64" => "100::1"
  }.each do |name, ip|
    test "blocks #{name}" do
      assert Address.blocked_ip?(ip), "Expected #{ip} to be blocked"
    end
  end

  test "ordinary public addresses still pass" do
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
