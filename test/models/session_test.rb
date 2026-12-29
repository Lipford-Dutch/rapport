require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = users(:member).sessions.create! }

  test "a session resumes with its id and its own secret, and nothing less" do
    assert_equal @session, Session.resume(@session.cookie_value)

    other = users(:owner).sessions.create!
    [ nil, @session.id, @session.id.to_s, @session.secret, [ @session.id ], [ @session.id, nil ],
      [ @session.id, other.secret ], [ @session.id, @session.secret_digest ], [ other.id, @session.secret ],
      [ [ @session.id ], @session.secret ], [ @session.id.to_s, @session.secret ] ].each do |value|
      assert_nil Session.resume(value), value.inspect
    end
    assert Session.exists?(@session.id)
  end

  test "only a digest of the secret is kept" do
    assert_not_includes @session.reload.attributes.values, @session.secret
    assert_nil Session.find(@session.id).secret
    assert_no_match @session.secret, @session.inspect
  end

  test "a secret starts with a letter" do
    assert Array.new(200) { users(:member).sessions.create!.secret }.all?(/\A[a-z][[:alnum:]]{32}\z/)
  end

  test "a session unused for 30 days does not resume, and is removed" do
    @session.update_columns(updated_at: 29.days.ago)
    assert Session.resume(@session.cookie_value)
    @session.update_columns(updated_at: 31.days.ago)
    assert_nil Session.resume(@session.cookie_value)
    assert_not Session.exists?(@session.id)
  end

  test "a deactivated member's session does not resume, and is removed" do
    users(:member).update_columns(deactivated_at: Time.current)
    assert_nil Session.resume(@session.cookie_value)
    assert_not Session.exists?(@session.id)
  end
end
