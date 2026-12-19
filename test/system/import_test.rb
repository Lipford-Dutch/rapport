require "application_system_test_case"

class ImportTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_current_path root_path
    assert_selector "h1", text: "Today"
  end

  test "imports contacts through the three steps" do
    visit contacts_path
    assert_selector "h1", text: "Contacts"
    find("summary[aria-label='More actions']").click
    within("details.menu[open]") { click_link "Import CSV" }
    assert_selector "h1", text: "Import CSV"
    assert_selector ".stepper__step[aria-current=step]", text: "Upload"
    choose "Contacts"
    attach_file "CSV file", file_fixture("contacts.csv")
    click_button "Upload and map columns"

    assert_selector "h1", text: "Map columns"
    assert_selector ".stepper__step[aria-current=step]", text: "Map columns"
    assert_selector ".chip--key", text: "Duplicate key", count: 2
    assert_text "Rows match existing contacts by External ID, then by email"
    within(".import-mapping__fields") { assert_text "Riley" }

    # Changing a column updates the sample preview and the duplicate-key mark live.
    select "Notes", from: "Title"
    within(".import-mapping__fields") { assert_selector "dt", text: "Notes" }
    select "Skip this column", from: "External ID"
    assert_text "Rows match existing contacts by email; a match is updated and the rest are created."
    select "Skip this column", from: "Email"
    assert_no_selector ".chip--key", text: "Duplicate key"
    assert_text "No column can match existing contacts, so every row creates a new contact."
    select "Email", from: "Email"
    select "External ID", from: "External ID"
    assert_selector ".chip--key", text: "Duplicate key", count: 2

    click_button "Check rows"
    assert_selector "h1", text: "Check and import"
    within(".import-counts") do
      assert_text "To create\n3"
      assert_text "To update\n1"
    end
    assert_text "In this file: 1 row matched by External ID."

    # The first click disables the button (a synthetic event submits nothing).
    page.execute_script("document.getElementById('import-run-form').dispatchEvent(new Event('submit', { cancelable: true }))")
    assert_button "Importing...", disabled: true
    visit preview_import_path

    click_button "Import 4 contacts"
    assert_selector "h1", text: "Import finished"
    assert_text "3 created, 1 updated, 0 unchanged, 0 skipped with errors."
    assert_equal "Founder", Contact.find_by!(external_id: "cont-1001").notes

    click_link "View contacts"
    assert_selector "a.table__name", text: "Riley Quinn"
  end

  test "rows with errors are shown by line before importing" do
    visit new_import_path(record_type: "Contact")
    attach_file "CSV file", file_fixture("contacts_bad.csv")
    click_button "Upload and map columns"
    assert_current_path mapping_import_path
    click_button "Check rows"
    assert_current_path preview_import_path
    assert_selector ".import-errors", text: "5 rows with errors"
    assert_selector ".import-errors tr", text: "4 Renewal date must be a valid date (YYYY-MM-DD)"
    click_button "Import 1 contact"
    assert_current_path run_import_path
    assert_text "1 created, 0 updated, 0 unchanged, 5 skipped with errors."
  end
end
