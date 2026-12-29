require "test_helper"

class AccountsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    @elsewhere = users(:member).sessions.create!(user_agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0) Version/18.0 Safari/604.1", ip_address: "192.0.2.7")
  end

  def change(current: "password123", password: "a-new-password", confirmation: password)
    patch password_account_path, params: { current_password: current, password: password, password_confirmation: confirmation }
  end

  test "any member changes their own password and is signed out everywhere else" do
    change
    assert_redirected_to account_path
    assert users(:member).reload.authenticate("a-new-password")
    assert_not Session.exists?(@elsewhere.id)
    get account_path
    assert_response :success
  end

  test "the current password must be right and the new one valid" do
    [ { current: "wrong" }, { current: "" }, { password: "" }, { password: "short" }, { confirmation: "different-one" } ].each do |bad|
      change(**bad)
      assert_response :unprocessable_entity, bad.inspect
      assert_select "[role=alert]"
      assert users(:member).reload.authenticate("password123"), bad.inspect
      assert Session.exists?(@elsewhere.id)
    end
    patch password_account_path, params: { current_password: { a: 1 }, password: [ "x" ] }
    assert_response :unprocessable_entity
  end

  test "lists the browsers signed in, and signs the others out" do
    current_id = Current.session.id
    users(:owner).sessions.create!
    get account_path
    assert_select ".sessions__item", 2
    assert_select "#session_#{@elsewhere.id}", /Safari on iOS\s+192\.0\.2\.7/
    assert_select "#session_#{current_id} .chip", "This browser"

    delete other_sessions_account_path
    assert_redirected_to account_path
    assert_equal 1, users(:member).sessions.count
    assert_equal 1, users(:owner).sessions.count
    get account_path
    assert_response :success
    assert_select "form[action=?]", other_sessions_account_path, count: 0
  end
end
