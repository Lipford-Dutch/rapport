require "test_helper"

class ApiTokenTest < ActiveSupport::TestCase
  test "generates rap_ prefixed 256-bit token and stores only SHA-256 digest" do
    token = ApiToken.generate_for!(user: users(:member), name: "Laptop CLI", agent_label: "Claude Code")
    raw = token.plaintext_token

    assert raw.start_with?("rap_")
    assert_equal 68, raw.length # "rap_" (4) + 64 hex chars (256 bits)
    assert_equal raw[0, 12], token.prefix
    assert_equal Digest::SHA256.hexdigest(raw), token.digest
    assert_not_equal raw, token.digest

    reloaded = ApiToken.find(token.id)
    assert_nil reloaded.plaintext_token
    assert_equal token, ApiToken.authenticate(raw)
    assert_nil ApiToken.authenticate("rap_invalid")
    assert_nil ApiToken.authenticate("not_a_rapport_token")
  end

  test "enforces expiration, revocation, and automatic revocation on user deactivation" do
    member = users(:member)
    expired = ApiToken.generate_for!(user: member, name: "Expired", expires_at: 1.minute.ago)
    assert_nil ApiToken.authenticate(expired.plaintext_token)

    active = ApiToken.generate_for!(user: member, name: "Active")
    assert_equal active, ApiToken.authenticate(active.plaintext_token)

    active.revoke!
    assert active.revoked?
    assert_nil ApiToken.authenticate(active.plaintext_token)

    another = ApiToken.generate_for!(user: member, name: "Auto-revoked")
    assert_equal another, ApiToken.authenticate(another.plaintext_token)

    member.deactivate!
    assert another.reload.revoked?
    assert_nil ApiToken.authenticate(another.plaintext_token)

    assert_raises(ActiveRecord::RecordInvalid) do
      ApiToken.generate_for!(user: member, name: "Blocked")
    end
  end

  test "debounces last_used_at updates to one minute" do
    token = ApiToken.generate_for!(user: users(:owner), name: "Debounce")
    t0 = Time.current.change(usec: 0)
    token.touch_last_used!(at: t0)
    assert_equal t0, token.reload.last_used_at

    token.touch_last_used!(at: t0 + 30.seconds)
    assert_equal t0, token.reload.last_used_at

    token.touch_last_used!(at: t0 + 61.seconds)
    assert_equal t0 + 61.seconds, token.reload.last_used_at
  end
end
