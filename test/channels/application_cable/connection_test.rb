require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  setup { @session = users(:member).sessions.create! }

  test "connects with the cookie a signed-in browser has" do
    cookies.signed[:rapport_sign_in] = @session.cookie_value
    connect
    assert_equal users(:member), connection.current_user
  end

  test "rejects no cookie, a cookie from before this version and a wrong secret" do
    assert_reject_connection { connect }
    [ [ :session_id, @session.id ], [ :rapport_session_id, @session.id ],
      [ :session_id, @session.cookie_value ], [ :rapport_session_id, @session.cookie_value ],
      [ :rapport_sign_in, @session.id ], [ :rapport_sign_in, [ @session.id, "wrong" ] ] ].each do |name, value|
      cookies.signed[name] = value
      assert_reject_connection { connect }
      cookies.delete(name)
    end
  end

  test "rejects a session unused for 30 days" do
    @session.update_columns(updated_at: 31.days.ago)
    cookies.signed[:rapport_sign_in] = @session.cookie_value
    assert_reject_connection { connect }
  end

  test "rejects a deactivated member" do
    users(:member).update_columns(deactivated_at: Time.current)
    cookies.signed[:rapport_sign_in] = @session.cookie_value
    assert_reject_connection { connect }
  end
end
