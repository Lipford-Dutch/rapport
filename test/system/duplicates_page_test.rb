require "application_system_test_case"

class DuplicatesPageTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:member).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "from contacts list to Find duplicates, dismiss one pair, and merge another" do
    keep = Contact.create!(first_name: "Jamie", last_name: "Keep", email: "jamie@dup.example")
    dup = Contact.create!(first_name: "Jamie", last_name: "Dup", email: "jamie@dup.example")
    not_dup_a = Contact.create!(first_name: "Robin", last_name: "A", phone: "(555) 610-2000")
    not_dup_b = Contact.create!(first_name: "Robin", last_name: "B", phone: "555.610.2000")

    visit contacts_path
    assert_selector "h1", text: "Contacts"
    find("summary[aria-label='More actions']").click
    click_link "Find duplicates"

    assert_selector "h1", text: "Duplicate contacts"
    assert_selector ".duplicate-pair[data-pair='#{keep.id}-#{dup.id}']", text: "Same email"
    assert_selector ".duplicate-pair[data-pair='#{not_dup_a.id}-#{not_dup_b.id}']", text: "Same phone"

    within(".duplicate-pair[data-pair='#{not_dup_a.id}-#{not_dup_b.id}']") do
      click_button "Not duplicates"
    end
    assert_no_selector ".duplicate-pair[data-pair='#{not_dup_a.id}-#{not_dup_b.id}']"

    within(".duplicate-pair[data-pair='#{keep.id}-#{dup.id}']") do
      click_link "Merge…"
    end

    assert_selector "h1", text: /Merge/
    assert_text "Jamie Keep"
    assert_text "Jamie Dup"
    check "confirm"
    click_button "Merge into Jamie Keep"

    assert_current_path contact_path(keep)
    assert_not Contact.exists?(dup.id)
  end
end
