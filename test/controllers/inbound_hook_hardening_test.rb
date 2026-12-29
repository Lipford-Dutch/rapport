require "test_helper"

# Signed inbound webhooks expire (B12) and the body limit is enforced before
# the body is read (B11).
class InboundHookHardeningTest < ActionDispatch::IntegrationTest
  # A request body that counts what is read from it and can refuse any read.
  class WatchedInput
    attr_reader :bytes_read

    def initialize(data, explode: false)
      @io = StringIO.new(data)
      @explode = explode
      @bytes_read = 0
    end

    def read(length = nil, buffer = nil)
      raise "the body was read" if @explode

      chunk = @io.read(length, buffer)
      @bytes_read += chunk.to_s.bytesize
      chunk
    end

    def gets = read
    def each(&) = (chunk = read) && yield(chunk)
    def rewind = @io.rewind
    def close = nil
  end

  setup do
    @raw = JSON.generate({ first_name: "Linus", email: "linus@example.com" })
  end

  def signed_hook(legacy:)
    hook = InboundWebhook.create!(name: "Signed", default_owner: users(:owner))
    hook.enable_signing_secret!
    hook.update!(accept_legacy_signatures: legacy)
    hook
  end

  def send_signed(hook, timestamp:, signed_content:)
    sig = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', hook.signing_secret, signed_content)}"
    headers = { "CONTENT_TYPE" => "application/json", "X-Rapport-Signature-256" => sig }
    headers["X-Rapport-Timestamp"] = timestamp.to_s if timestamp
    post inbound_hook_path(token: hook.token), params: @raw, headers: headers
  end

  test "a new signed webhook refuses legacy signatures by default" do
    assert_not InboundWebhook.new.accept_legacy_signatures
  end

  test "a strict webhook needs a fresh timestamp signed together with the body" do
    freeze_time
    hook = signed_hook(legacy: false)
    now = Time.now.to_i

    send_signed(hook, timestamp: nil, signed_content: @raw)
    assert_response :unauthorized

    send_signed(hook, timestamp: now, signed_content: @raw)
    assert_response :unauthorized, "a signature over the body alone is not enough"

    old = now - 301
    send_signed(hook, timestamp: old, signed_content: "#{old}.#{@raw}")
    assert_response :unauthorized, "replayed after five minutes"

    ahead = now + 301
    send_signed(hook, timestamp: ahead, signed_content: "#{ahead}.#{@raw}")
    assert_response :unauthorized

    send_signed(hook, timestamp: "soon", signed_content: "soon.#{@raw}")
    assert_response :unauthorized

    send_signed(hook, timestamp: now - 200, signed_content: "#{now - 200}.#{@raw}")
    assert_response :created
  end

  test "a webhook that accepts legacy signatures keeps the old forms" do
    hook = signed_hook(legacy: true)
    send_signed(hook, timestamp: nil, signed_content: @raw)
    assert_response :created

    old = Time.now.to_i - 86_400
    send_signed(hook, timestamp: old, signed_content: "#{old}.#{@raw}")
    assert_response :ok
  end

  test "the owner turns legacy signatures off on the inbound webhooks page" do
    hook = signed_hook(legacy: true)
    sign_in_as users(:owner)
    get inbound_webhooks_path
    assert_select "input[type=checkbox][name='inbound_webhook[accept_legacy_signatures]']", 1
    assert_match "Accept legacy signatures", response.body

    patch inbound_webhook_path(hook), params: { inbound_webhook: { accept_legacy_signatures: "0" } }
    assert_not hook.reload.accept_legacy_signatures
  end

  test "an unknown token is refused before the body is read" do
    post inbound_hook_path(token: "inb_nope"), headers: { "CONTENT_TYPE" => "application/json" },
      env: { "rack.input" => WatchedInput.new(@raw, explode: true), "CONTENT_LENGTH" => @raw.bytesize.to_s }
    assert_response :not_found
  end

  test "a Content-Length over the limit is refused without reading" do
    hook = InboundWebhook.create!(name: "Open", default_owner: users(:owner))
    post inbound_hook_path(token: hook.token), headers: { "CONTENT_TYPE" => "application/json" },
      env: { "rack.input" => WatchedInput.new(@raw, explode: true),
             "CONTENT_LENGTH" => (InboundHooksController::MAX_PAYLOAD_BYTES + 1).to_s }
    assert_response :content_too_large
  end

  test "without a Content-Length at most the limit and one byte are read" do
    hook = InboundWebhook.create!(name: "Open", default_owner: users(:owner))
    input = WatchedInput.new("x" * (InboundHooksController::MAX_PAYLOAD_BYTES * 4))
    post inbound_hook_path(token: hook.token), headers: { "CONTENT_TYPE" => "application/json" },
      env: { "rack.input" => input, "CONTENT_LENGTH" => nil, "HTTP_TRANSFER_ENCODING" => "chunked" }
    assert_response :content_too_large
    assert_operator input.bytes_read, :<=, InboundHooksController::MAX_PAYLOAD_BYTES + 1
  end
end
