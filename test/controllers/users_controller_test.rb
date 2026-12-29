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

  test "the add form offers a role, Member by default, and adds an owner when asked" do
    sign_in_as(users(:owner))
    get users_path
    assert_select "input[type=radio][name='user[role]'][value=member][checked]"
    assert_select "input[type=radio][name='user[role]'][value=owner]:not([checked])"

    post users_path, params: { user: { name: "Jo Park", email_address: "jo@example.com", role: "owner",
                                       password: "password123", password_confirmation: "password123" } }
    assert_redirected_to users_path
    assert User.find_by!(email_address: "jo@example.com").owner?

    post users_path, params: { user: { name: "Ann Lee", email_address: "ann@example.com", role: "admin",
                                       password: "password123", password_confirmation: "password123" } }
    assert User.find_by!(email_address: "ann@example.com").member?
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

    patch promote_user_path(users(:member))
    assert_response :forbidden
    patch demote_user_path(target)
    assert_response :forbidden
  end

  test "an owner promotes a member, who can then demote them back" do
    sign_in_as(users(:owner))
    get users_path
    assert_select "form[action=?]", promote_user_path(users(:member))
    assert_select "form[action=?]", demote_user_path(users(:owner)), count: 0

    patch promote_user_path(users(:member))
    assert_redirected_to users_path
    assert users(:member).reload.owner?

    get users_path
    assert_select "form[action=?]", demote_user_path(users(:member))
    patch demote_user_path(users(:owner))
    assert_redirected_to root_path, "an owner who steps down cannot see Users"
    assert users(:owner).reload.member?
  end

  test "deactivating asks first, and what it says is true: reactivating does not bring tokens back" do
    member = users(:member)
    token = ApiToken.generate_for!(user: member, name: "Script")
    member.sessions.create!
    sign_in_as(users(:owner))
    get users_path
    text = css_select("form[action='#{deactivate_user_path(member)}']").first["data-turbo-confirm"]
    assert_match "Deactivate #{member.name}? They are signed out everywhere", text
    assert_match "reactivating them later does not bring the tokens back", text

    assert_no_difference -> { member.reload && Contact.where(owner: member).count + Deal.where(owner: member).count } do
      patch deactivate_user_path(member)
      patch reactivate_user_path(member)
    end
    assert_predicate member.reload, :active?
    assert_empty member.sessions
    assert_predicate token.reload, :revoked?
  end

  test "making an owner a member says what they lose, and stepping down says who can undo it" do
    users(:member).promote!
    sign_in_as(users(:owner))
    get users_path
    other = css_select("form[action='#{demote_user_path(users(:member))}']").first["data-turbo-confirm"]
    own = css_select("form[action='#{demote_user_path(users(:owner))}']").first["data-turbo-confirm"]
    [ other, own ].each { |text| assert_match "no longer be able to manage users, workspace settings, packs, webhooks", text }
    assert_match "An owner can make them an owner again.", other
    assert_match "Only another owner can make you an owner again.", own
  end

  test "the last active owner is never demoted" do
    users(:deactivated_member).update!(role: "owner")
    sign_in_as(users(:owner))
    patch demote_user_path(users(:owner))
    assert_redirected_to users_path
    assert_match "only active owner", flash[:alert]
    assert users(:owner).reload.owner?
  end

  test "an owner's own password is changed on the account page, not here" do
    sign_in_as(users(:owner))
    patch reset_password_user_path(users(:owner)), params: { password: "newpassword456", password_confirmation: "newpassword456" }
    assert_redirected_to account_path
    assert users(:owner).reload.authenticate("password123")

    get users_path
    assert_select "form[popover][action=?]", reset_password_user_path(users(:member))
    assert_select "button[popovertarget=reset_password_user_2]"
  end
end
