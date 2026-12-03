require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  test "owner can view users and add a member" do
    sign_in_as(users(:owner))

    get users_path
    assert_response :success
    assert_select "h1", "Users"

    assert_difference -> { User.count }, 1 do
      post users_path, params: {
        user: {
          name: "Taylor Brooks",
          email_address: "taylor@example.com",
          password: "password123",
          password_confirmation: "password123"
        }
      }
    end

    assert_redirected_to users_path
    created = User.find_by!(email_address: "taylor@example.com")
    assert created.member?
  end

  test "owner can reset a member password" do
    sign_in_as(users(:owner))
    member = users(:member)

    patch reset_password_user_path(member), params: {
      password: "newpassword456",
      password_confirmation: "newpassword456"
    }
    assert_redirected_to users_path
    assert member.reload.authenticate("newpassword456")
  end

  test "owner can deactivate and reactivate a member, but not self" do
    owner = users(:owner)
    member = users(:member)
    sign_in_as(owner)

    patch deactivate_user_path(member)
    assert_redirected_to users_path
    assert member.reload.deactivated?

    patch reactivate_user_path(member)
    assert_redirected_to users_path
    assert member.reload.active?

    patch deactivate_user_path(owner)
    assert_redirected_to users_path
    assert owner.reload.active?
  end

  test "member receives 403 forbidden on all user management routes" do
    sign_in_as(users(:member))
    target = users(:owner)

    get users_path
    assert_response :forbidden

    post users_path, params: {
      user: { name: "Nope", email_address: "nope@example.com", password: "password123", password_confirmation: "password123" }
    }
    assert_response :forbidden

    patch reset_password_user_path(target), params: { password: "newpassword123", password_confirmation: "newpassword123" }
    assert_response :forbidden

    patch deactivate_user_path(target)
    assert_response :forbidden

    patch reactivate_user_path(users(:deactivated_member))
    assert_response :forbidden
  end
end
