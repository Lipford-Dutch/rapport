require "application_system_test_case"

class SetupAndSigninTest < ApplicationSystemTestCase
  test "first-run setup creates owner, locks setup, signs out and signs back in" do
    Session.delete_all
    User.delete_all

    visit root_path
    assert_selector "h1", text: "Create owner account"

    fill_in "Name", with: "Initial Owner"
    fill_in "Email address", with: "initial@example.com"
    fill_in "Password", with: "password123"
    fill_in "Confirm password", with: "password123"
    click_button "Create owner account"

    assert_selector "h1", text: "Contacts"
    assert_selector ".sidebar__member", text: "Initial Owner"

    # Setup is no longer reachable once a user exists.
    visit setup_path
    assert_selector "h1", text: "Contacts"

    # Sign out
    click_button "Sign out"
    assert_selector "h1", text: "Sign in"

    # Setup redirects to sign-in when unauthenticated
    visit setup_path
    assert_selector "h1", text: "Sign in"

    # Sign back in
    fill_in "Email address", with: "initial@example.com"
    fill_in "Password", with: "password123"
    click_button "Sign in"

    assert_selector "h1", text: "Contacts"
  end

  test "theme switcher persists selection in localStorage" do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"

    assert_selector "h1", text: "Contacts"
    click_button "Dark"
    assert_equal "dark", evaluate_script("document.documentElement.dataset.theme")
    assert_equal "dark", evaluate_script("window.localStorage.getItem('rapport:theme')")
  end
end
