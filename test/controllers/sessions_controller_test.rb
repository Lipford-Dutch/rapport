require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "new renders sign-in page" do
    get new_session_path
    assert_response :success
    assert_select "h1", "Sign in"
  end

  test "create signs in an active user" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_redirected_to root_url
    assert cookies[:session_id].present?
  end

  test "create rejects invalid credentials" do
    post session_path, params: { email_address: users(:owner).email_address, password: "wrongpassword" }
    assert_redirected_to new_session_path
    assert cookies[:session_id].blank?
  end

  test "create rejects deactivated user" do
    post session_path, params: { email_address: users(:deactivated_member).email_address, password: "password123" }
    assert_redirected_to new_session_path
    assert cookies[:session_id].blank?
  end

  test "deactivating a signed-in user invalidates their session" do
    member = users(:member)
    sign_in_as(member)
    get contacts_path
    assert_response :success

    member.deactivate!
    get contacts_path
    assert_redirected_to new_session_path
  end

  test "destroy signs out" do
    sign_in_as(users(:owner))
    delete session_path
    assert_redirected_to new_session_path
    assert cookies[:session_id].blank?
  end

  test "the session cookie is HttpOnly and SameSite=Lax" do
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    cookie = Array(response.headers["set-cookie"]).join("\n").downcase
    assert_match(/session_id=[^\n]*httponly/, cookie)
    assert_match(/session_id=[^\n]*samesite=lax/, cookie)
  end

  # The test cache is a null store; count in memory here. accept.sh checks the
  # same limit against Solid Cache in a production server.
  test "sign-in attempts past the limit get 429" do
    store = ActiveSupport::Cache::MemoryStore.new
    limiter = SessionsController.cache_store
    limiter.singleton_class.define_method(:increment) { |*args, **options| store.increment(*args, **options) }
    10.times do
      post session_path, params: { email_address: users(:owner).email_address, password: "wrongpassword" }
      assert_redirected_to new_session_path
    end
    post session_path, params: { email_address: users(:owner).email_address, password: "password123" }
    assert_response :too_many_requests
    assert_select "[role=alert]", /Too many sign-in attempts/
    assert cookies[:session_id].blank?
  ensure
    limiter.singleton_class.remove_method(:increment)
  end
end
