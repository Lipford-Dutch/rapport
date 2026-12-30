require "application_system_test_case"

class SetupAndSigninTest < ApplicationSystemTestCase
  test "first-run setup creates owner, locks setup, signs out and signs back in" do
    delete_all_users

    visit root_path
    assert_selector "h1", text: "Create owner account"

    fill_in "Name", with: "Initial Owner"
    fill_in "Email address", with: "initial@example.com"
    fill_in "Password", with: "password123"
    fill_in "Confirm password", with: "password123"
    click_button "Create owner account"

    assert_selector "h1", text: "Today"
    assert_selector ".sidebar__member", text: "Initial Owner"

    # Setup is no longer reachable once a user exists.
    visit setup_path
    assert_selector "h1", text: "Today"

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

    assert_selector "h1", text: "Today"
  end

  test "theme switcher persists selection in localStorage" do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"

    assert_selector "h1", text: "Today"
    assert_no_selector ".sidebar .theme-switcher"
    find(".sidebar__account").click
    within(".theme-switcher") { click_button "Dark" }
    assert_selector ".theme-switcher button[aria-pressed='true']", text: "Dark"
    assert_equal "dark", evaluate_script("document.documentElement.dataset.theme")
    assert_equal "dark", evaluate_script("window.localStorage.getItem('rapport:theme')")
  end

  test "a chosen theme is on the page before anything paints, with no controller's help" do
    visit new_session_path
    page.execute_script("window.localStorage.setItem('rapport:theme', 'dark')")
    visit new_session_path
    assert_equal "dark", evaluate_script("document.documentElement.dataset.theme")
    script = find("head script", text: "rapport:theme", visible: :all)
    assert script["nonce"].present?
  ensure
    page.execute_script("window.localStorage.clear()") rescue nil
  end

  test "a script the policy does not know is refused, and the suite would notice" do
    visit new_session_path
    page.execute_script(<<~JS)
      const script = document.createElement("script")
      script.textContent = "window.injected = true"
      document.head.append(script)
    JS
    assert_nil evaluate_script("window.injected")
    refused = page.driver.browser.logs.get(:browser).map(&:message).grep(/content security policy/i)
    assert_equal 1, refused.size, "the log every other test is checked against"
  end

  test "a member changes their own password and an owner resets one from an unclipped popover" do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit users_path
    find("button[aria-label='Reset password for Sam Chen']").click
    popover = find("#reset_password_user_2[data-placed]")
    assert page.evaluate_script(<<~JS, popover), "the whole popover is in view and on top"
      (() => {
        const box = arguments[0].getBoundingClientRect()
        const on = (x, y) => arguments[0].contains(document.elementFromPoint(x, y))
        return box.top >= 0 && box.bottom <= innerHeight && box.right <= innerWidth &&
          on(box.left + 12, box.top + 12) && on(box.right - 12, box.bottom - 12)
      })()
    JS
    within(popover) do
      fill_in "New password", with: "fresh-password"
      fill_in "Confirm", with: "fresh-password"
      question = "Reset Sam Chen's password? They are signed out everywhere and need the new password to sign in. Their API tokens keep working."
      say_no(question) { click_button "Save password" }
      assert_field "New password", with: "fresh-password"
      say_yes(question) { click_button "Save password" }
    end
    assert_text "Password reset for Sam Chen."

    click_button "Sign out"
    # Typed before Turbo shows the sign-in page, the email is lost (issue #129).
    assert_selector ".auth-card__title", text: "Sign in"
    fill_in "Email address", with: users(:member).email_address
    fill_in "Password", with: "fresh-password"
    click_button "Sign in"
    find(".sidebar__account").click
    fill_in "Current password", with: "fresh-password"
    fill_in "New password", with: "another-password"
    fill_in "Confirm new password", with: "another-password"
    click_button "Change password"
    assert_text "Password changed."
  end
end
