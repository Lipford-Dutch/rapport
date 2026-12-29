require "application_system_test_case"

class ContactsAndCompaniesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "a long email in Details wraps without splitting the domain" do
    contact = contacts(:jordan)
    contact.update!(email: "alexandria@northstar.example")
    visit contact_path(contact)
    link = find(".facts a[href='mailto:#{contact.email}']")
    assert_equal contact.email, link.text
    domain_lines = link.evaluate_script(<<~JS)
      (() => {
        const domain = this.textContent.split("@")[1]
        const range = document.createRange()
        range.setStart(this.lastChild, this.lastChild.length - domain.length)
        range.setEnd(this.lastChild, this.lastChild.length)
        return range.getClientRects().length
      })()
    JS
    assert_equal 1, domain_lines
  end

  test "an open menu closes on an outside click, on Escape, and when another menu opens" do
    filter = find("details.menu", text: "Filter")
    filter.find("summary").click
    assert_selector "details.menu[open]", count: 1

    find("h1", text: "Contacts").click
    assert_no_selector "details.menu[open]"

    filter.find("summary").click
    assert_selector "details.menu[open]", count: 1
    find("details.menu", text: "Columns").find("summary").click
    assert_selector "details.menu[open]", count: 1
    assert_selector "details.menu[open]", text: "Columns"

    send_keys :escape
    assert_no_selector "details.menu[open]"
    assert_equal "Columns", page.evaluate_script("document.activeElement.textContent.trim()")
  end

  test "full company and contact lifecycle: create, link, edit, archive, restore, sort" do
    # Create a company
    click_link "Companies"
    assert_selector "h1", text: "Companies"
    click_link "Add a company"
    assert_selector "h1", text: "Add a company"

    fill_in "Name", with: "Beacon Works"
    fill_in "Website", with: "https://beacon.example"
    fill_in "Phone", with: "555-0155"
    fill_in "Address", with: "10 Pier St"
    fill_in "About this company", with: "Key partner"
    click_button "Add company"

    assert_selector "h1", text: "Beacon Works"
    assert_link "beacon.example", href: "https://beacon.example"

    # Edit company
    click_link "Edit"
    fill_in "Phone", with: "555-0166"
    click_button "Save company"
    assert_text "555-0166"

    # Create a contact linked to the company
    click_link "Contacts"
    assert_selector "h1", text: "Contacts"
    click_link "Add a contact"
    assert_selector "h1", text: "Add a contact"
    fill_in "First name", with: "Avery"
    fill_in "Last name", with: "Stone"
    fill_in "Email", with: "avery@beacon.example"
    fill_in "Phone", with: "555-0170"
    fill_in "Title", with: "Manager"
    pick_option "Beacon Works", from: "Company"
    fill_in "About this contact", with: "Intro call scheduled."
    click_button "Add contact"

    assert_selector "h1", text: "Avery Stone"
    assert_link "Beacon Works"

    # Edit contact
    click_link "Edit"
    fill_in "Title", with: "Senior Manager"
    click_button "Save contact"
    assert_text "Senior Manager"

    # Archive and restore contact
    find("summary[aria-label='More actions']").click
    click_button "Archive"
    assert_selector ".chip", text: "Archived"

    click_link "Contacts"
    assert_no_link "Avery Stone"
    click_link "Archived"
    assert_link "Avery Stone"

    click_link "Avery Stone"
    assert_selector "h1", text: "Avery Stone"
    find("summary[aria-label='More actions']").click
    click_button "Restore"
    assert_no_selector ".chip", text: "Archived"

    # Archive and restore company
    click_link "Beacon Works"
    assert_selector "h1", text: "Beacon Works"
    find("summary[aria-label='More actions']").click
    click_button "Archive"
    assert_selector ".chip", text: "Archived"

    find("summary[aria-label='More actions']").click
    click_button "Restore"
    assert_no_selector ".chip", text: "Archived"

    # Sort contacts by Name descending
    click_link "Contacts"
    click_link "Name"
    assert_selector "th[aria-sort='descending']"
  end

  test "contacts pagination shows 50 per page and navigates to page 2" do
    52.times do |i|
      Contact.create!(first_name: format("Person%02d", i), last_name: format("Z%02d", i))
    end

    visit contacts_path
    assert_selector "nav.pagination", text: "Page 1 of 2"
    click_link "Next"
    assert_selector "nav.pagination", text: "Page 2 of 2"
  end
end
