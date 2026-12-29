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
    [ other, own ].each { |text| assert_match "delete other people's timeline entries, change or delete other people's shared views, or revoke other people's tokens", text }
    assert_match "An owner can make them an owner again.", other
    assert_match "In the app, only another owner can make you an owner again.", own
  end

  test "an owner made a member, by another owner or by themselves, loses what the confirmation names" do
    [ users(:owner), users(:member) ].each do |demoted|
      by, other = users(:owner), (users(:owner) == demoted ? users(:member) : users(:owner))
      users(:owner).update!(role: "owner")
      users(:member).update!(role: "owner")
      entries = Array.new(2) { contacts(:jordan).activities.create!(kind: "note", body: "Theirs", user: other, occurred_at: Time.current) }
      views = Array.new(2) { |i| SavedView.create!(record_type: "Contact", name: "Theirs #{demoted.id} #{i}", shared: true, created_by: other) }
      tokens = Array.new(2) { ApiToken.generate_for!(user: other, name: "Theirs") }

      act = lambda do |i|
        delete activity_path(entries[i])
        delete saved_view_path(views[i])
        patch revoke_api_token_path(tokens[i])
        [ Activity.exists?(entries[i].id), SavedView.exists?(views[i].id), !tokens[i].reload.revoked? ]
      end
      sign_in_as(demoted)
      assert_equal [ false, false, false ], act.call(0), "an owner may"

      sign_in_as(by)
      patch demote_user_path(demoted)
      assert demoted.reload.member?
      sign_in_as(demoted)
      assert_equal [ true, true, true ], act.call(1), "a member may not"
      [ users_path, general_settings_path, packs_path, webhooks_path, connected_apps_path, custom_fields_path, pipelines_path ].each do |path|
        get path
        assert_response :forbidden, path
      end
    end
  end

  test "resetting a password asks first, and what it says is true" do
    member = users(:member)
    token = ApiToken.generate_for!(user: member, name: "Script")
    browser = open_session
    sign_in = ->(password) { browser.post session_path, params: { email_address: member.email_address, password: password } }
    sign_in.call("password123")
    sign_in_as(users(:owner))
    get users_path
    gone = users(:deactivated_member)
    asked = [ member, gone ].map { |user| css_select("form[action='#{reset_password_user_path(user)}']").first["data-turbo-confirm"] }
    assert_equal "Reset #{member.name}'s password? They are signed out everywhere and need the new password to sign in. Their API tokens keep working.", asked.first

    patch reset_password_user_path(member), params: { password: "newpassword123", password_confirmation: "newpassword123" }
    browser.get contacts_path
    assert_equal new_session_url, browser.response.location
    sign_in.call("password123")
    assert_equal new_session_url, browser.response.location, "the old password"
    sign_in.call("newpassword123")
    browser.get contacts_path
    assert_equal 200, browser.response.status
    browser.get "/api/v1/contacts", headers: { "Authorization" => "Bearer #{token.plaintext_token}" }
    assert_equal 200, browser.response.status

    assert_equal "Reset #{gone.name}'s password? They still cannot sign in until you reactivate them.", asked.last
    patch reset_password_user_path(gone), params: { password: "newpassword123", password_confirmation: "newpassword123" }
    open_session do |other|
      other.post session_path, params: { email_address: gone.email_address, password: "newpassword123" }
      assert_equal new_session_url, other.response.location
    end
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
