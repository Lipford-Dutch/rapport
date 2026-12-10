require "application_system_test_case"

class TablesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "clicking anywhere on a contact row opens the contact" do
    row = find("tr.table__row--clickable", text: "Jordan Ellis")
    row.find("td[data-label='Title']").click
    assert_selector "h1", text: "Jordan Ellis"
  end

  test "a Ctrl-click on a row opens the record in a new tab" do
    modifier = RUBY_PLATFORM.include?("darwin") ? :meta : :control
    new_window = window_opened_by do
      find("tr.table__row--clickable", text: "Jordan Ellis").find("td[data-label='Title']").click(modifier)
    end
    within_window(new_window) { assert_selector "h1", text: "Jordan Ellis" }
    assert_selector "h1", text: "Contacts"
    new_window.close
  end

  test "a secondary link in a row goes to its own record, not the row's" do
    find("tr.table__row--clickable", text: "Jordan Ellis").find("a.table__link").click
    assert_selector "h1", text: companies(:northstar).name
  end

  test "selecting text in a row does not open the record" do
    cell = find("tr.table__row--clickable", text: "Jordan Ellis").find("td[data-label='Title']")
    page.execute_script(<<~JS, cell)
      const range = document.createRange()
      range.selectNodeContents(arguments[0])
      const sel = window.getSelection()
      sel.removeAllRanges()
      sel.addRange(range)
    JS
    cell.click
    assert_selector "h1", text: "Contacts"
  end

  test "deal and company rows open their records" do
    click_link "Deals"
    find("tr.table__row--clickable", text: "Northstar renewal").find("td[data-label='Owner']").click
    assert_selector "h1", text: "Northstar renewal"

    click_link "Companies"
    find("tr.table__row--clickable", text: companies(:northstar).name).find("td[data-label='Phone']").click
    assert_selector "h1", text: companies(:northstar).name
  end

  test "Import and Export sit in the More menu" do
    assert_no_link "Import CSV"
    find("summary[aria-label='More actions']").click
    within("details.menu[open]") do
      assert_link "Export CSV"
      click_link "Import CSV"
    end
    assert_selector "h1", text: "Import CSV"
  end

  test "an activity time shows the year and a 12-hour clock" do
    visit contact_path(contacts(:jordan))
    time = find("time[data-controller='local-time']", match: :first)
    assert_match(/\A[A-Z][a-z]{2} \d{1,2}, \d{4} · \d{1,2}:\d{2} [AP]M\z/, time.text)
  end
end
