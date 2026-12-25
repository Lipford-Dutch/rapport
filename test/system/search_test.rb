require "application_system_test_case"

class SearchTest < ApplicationSystemTestCase
  setup do
    Rapport::Search.rebuild!
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "slash opens search, results load as you type, arrows and enter open one" do
    find("body").send_keys("/")
    assert_selector "dialog.search-dialog[open]"
    assert_equal "global-search", page.evaluate_script("document.activeElement.id")

    fill_in "global-search", with: "pricing"
    within("dialog.search-dialog") do
      assert_selector ".search-group__title", text: "Activities"
      assert_selector "a.search-result", text: "Call · Jordan Ellis"
    end

    find("#global-search").send_keys(:down)
    assert_equal "Call · Jordan Ellis", page.evaluate_script("document.activeElement.querySelector('.search-result__title span').textContent").strip
    page.driver.browser.action.send_keys(:enter).perform

    assert_selector "h1", text: "Jordan Ellis"
    assert_no_selector "dialog.search-dialog[open]"
  end

  test "control k opens search from inside a field and enter shows the full page" do
    visit new_contact_path
    find_field("First name").send_keys([ :control, "k" ])
    assert_selector "dialog.search-dialog[open]"

    fill_in "global-search", with: "Harbor"
    within("dialog.search-dialog") { assert_selector "a.search-result", text: "Harbor Books" }
    find("#global-search").send_keys(:enter)

    assert_selector "h1", text: "Search"
    assert_selector ".search-group__title", text: "Companies"
    assert_field "q", with: "Harbor"
  end

  test "the sidebar trigger opens search and escape closes it" do
    find("a.sidebar__search").click
    assert_selector "dialog.search-dialog[open]"
    find("#global-search").send_keys(:escape)
    assert_no_selector "dialog.search-dialog[open]"
  end

  test "standalone tasks open Today from the palette" do
    find("body").send_keys("/")
    fill_in "global-search", with: "price list"
    find("dialog a.search-result", text: "Update the price list").click
    assert_current_path today_path
    assert_selector "h1", text: "Today"
  end

  # Turbo fetches a link the pointer rests on. Sent signed out (the session
  # ended while the page was open), that fetch is not a page anyone asked for.
  test "resting the pointer on Search while signed out does not make sign-in land there" do
    find("h1", text: "Contacts").hover
    page.driver.browser.manage.delete_cookie("rapport_session_id")
    find("a.sidebar__search").hover
    prefetched = "performance.getEntriesByType('resource').some(e => new URL(e.name).pathname === '#{search_path}' && e.responseEnd > 0)"
    page.document.synchronize { page.evaluate_script(prefetched) || raise(Capybara::ElementNotFound, "no prefetch of #{search_path}") }

    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "the dialog explains custom-field matches without showing raw index text" do
    CustomField.create!(record_type: "Contact", key: "referred_by", label: "Referred by", field_type: "text")
    contacts(:jordan).update!(custom_fields: { referred_by: "Henrietta Quill" })

    find("body").send_keys("/")
    fill_in "global-search", with: "Henrietta"
    within("dialog.search-dialog") do
      assert_selector "a.search-result", text: "Jordan Ellis"
      assert_selector ".search-result__snippet", text: "Northstar Supply · jordan@northstar.example · 555-0141"
      assert_selector ".search-result__match", text: "Referred by: Henrietta Quill"
      assert_no_text "cont-jordan"
    end
  end
end
