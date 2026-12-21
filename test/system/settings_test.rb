require "application_system_test_case"

class SettingsSystemTest < ApplicationSystemTestCase
  def sign_in(user)
    visit new_session_path
    fill_in "Email", with: user.email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "a member's sidebar has one Settings entry that lists only the member's sections" do
    sign_in users(:member)
    within(".sidebar") do
      assert_no_link "Users"
      assert_no_link "Webhooks"
      assert_no_selector ".theme-switcher"
      click_link "Settings"
    end
    assert_selector "h1", text: "Settings"
    assert_selector ".settings-index__label", count: 1, text: "API & Agents"
    click_link "API & Agents"
    assert_selector "h1", text: "API & Agents"
    assert_selector ".settings-nav a[aria-current='page']", text: "API & Agents"
    assert_selector ".sidebar a[aria-current='page']", text: "Settings"
  end

  test "a member who opens an owner-only page gets a page with a way back" do
    sign_in users(:member)
    visit users_path
    assert_selector "h1", text: "Only owners can open this"
    assert_text users(:owner).name
    click_link "Go to Today"
    assert_selector "h1", text: "Today"
  end

  test "? lists the keyboard shortcuts and Esc closes the list" do
    sign_in users(:member)
    visit contacts_path
    find("body").send_keys("?")
    within("dialog#shortcuts-dialog[open]") do
      assert_text "Keyboard shortcuts"
      assert_text "Go to Contacts"
      assert_text "Add a new one on this page"
    end
    find("body").send_keys(:escape)
    assert_no_selector "dialog#shortcuts-dialog[open]"
    find("body").send_keys("/")
    within("dialog.search-dialog[open]") { assert_text "lists every keyboard shortcut" }
  end

  test "connected apps offers two paths, each its own short form" do
    sign_in users(:owner)
    visit connected_apps_path
    assert_no_field "Pairing code"
    find("summary", text: "I have a code from the other app").click
    assert_field "The other app's address"
    assert_field "Pairing code"
    assert_no_field "connect_server_origin"
    within("#connect-with-code") { find("summary", text: "Advanced").click }
    assert_field "connect_server_origin"
    find("summary", text: "Make a code for the other app").click
    assert_no_field "Pairing code"
    assert_button "Make a pairing code"
  end

  test "an owner adds another owner, and the theme switch lives on the account page" do
    sign_in users(:owner)
    within(".sidebar") { click_link "Settings" }
    click_link "Users"
    click_link "Add a member"
    fill_in "Name", with: "Jo Park"
    fill_in "Email address", with: "jo@example.com"
    fill_in "Password", with: "password123"
    fill_in "Confirm password", with: "password123"
    choose "Owner"
    click_button "Add member"
    assert_text "Added Jo Park."
    within(find("tr", text: "Jo Park")) { assert_text "Owner" }

    find(".sidebar__account").click
    within(".theme-switcher") { click_button "Light" }
    assert_equal "light", evaluate_script("document.documentElement.dataset.theme")
  end
end
