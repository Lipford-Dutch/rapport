require "application_system_test_case"

class RecordMergeSystemTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "a contact saved twice is merged from the duplicate note, after a preview and a confirmation" do
    visit new_contact_path
    fill_in "First name", with: "Jordan"
    fill_in "Last name", with: "Ellis"
    fill_in "Email", with: "jordan@northstar.example"
    fill_in "Phone", with: "(555) 777-0199"
    assert_selector ".duplicate-note a", text: "Jordan Ellis"
    click_button "Add contact"
    assert_text "Contact created."
    duplicate = Contact.order(:id).last

    click_link "Merge into Jordan Ellis"
    assert_selector "h1", text: "Merge Jordan Ellis into another contact"
    within("[data-merge-field='phone']") do
      assert_text "555-0141"
      assert_text "(555) 777-0199"
    end
    assert_selector "[data-merge-notes]", text: "Phone: (555) 777-0199"

    # Clicking Preview merge again keeps the chosen survivor in the picker
    expecting_new_page { click_button "Preview merge" }
    assert_selector "[data-merge-preview]"
    assert_selector "[data-merge-notes]", text: "Phone: (555) 777-0199"

    click_button "Merge into Jordan Ellis"
    assert_equal merge_contact_path(duplicate, into: contacts(:jordan).id), URI(current_url).request_uri, "the box must be ticked"
    assert Contact.exists?(duplicate.id)

    check "confirm"
    click_button "Merge into Jordan Ellis"
    assert_text "Merged Jordan Ellis into Jordan Ellis."
    assert_text "Merged Jordan Ellis (contact ##{duplicate.id}) into this contact."
    assert_not Contact.exists?(duplicate.id)

    # Visiting the old URL redirects to the survivor with a notice
    visit contact_path(duplicate.id)
    assert_current_path contact_path(contacts(:jordan))
    assert_text "This contact was merged into Jordan Ellis."
  end

  test "a company is merged into another found with the picker from its page" do
    duplicate = Company.create!(name: "Harbour Books Ltd", phone: "555-0177")
    Contact.create!(first_name: "Quinn", company: duplicate)

    visit company_path(duplicate)
    assert_selector "h1", text: "Harbour Books Ltd"
    find("summary[aria-label='More actions']").click
    within("details.menu[open]") { click_link "Merge into another company…" }
    assert_selector "h1", text: "Merge Harbour Books Ltd into another company"
    pick_option "Harbor Books", from: "Or find the company to keep", search: "Harbor"
    click_button "Preview merge"

    assert_selector "[data-merge-moves] li", text: "1 contact"
    check "confirm"
    click_button "Merge into Harbor Books"
    assert_text "Merged Harbour Books Ltd into Harbor Books."
    assert_equal companies(:harbor), Contact.find_by(first_name: "Quinn").company
  end
end
