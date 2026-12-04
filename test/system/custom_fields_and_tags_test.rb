require "application_system_test_case"

class CustomFieldsAndTagsTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Contacts"
  end

  test "owner adds a field of each type and fills them in on a contact" do
    click_link "Custom fields"
    assert_selector "h1", text: "Custom fields"

    # Add text field
    fill_in "Label", with: "Campaign code"
    fill_in "Key", with: "campaign_code"
    select "Text", from: "Type"
    fill_in "Group", with: "Onboarding"
    click_button "Add field"
    assert_text "Added Campaign code."

    # Add number field
    fill_in "Label", with: "Seat count"
    fill_in "Key", with: "seat_count"
    select "Number", from: "Type"
    fill_in "Group", with: "Onboarding"
    click_button "Add field"
    assert_text "Added Seat count."

    # Add date field
    fill_in "Label", with: "Launch date"
    fill_in "Key", with: "launch_date"
    select "Date", from: "Type"
    fill_in "Group", with: "Onboarding"
    click_button "Add field"
    assert_text "Added Launch date."

    # Add select field
    fill_in "Label", with: "Support plan"
    fill_in "Key", with: "support_plan"
    select "Select", from: "Type"
    fill_in "Group", with: "Onboarding"
    fill_in "Select options", with: "Basic\nPriority\nDedicated"
    click_button "Add field"
    assert_text "Added Support plan."

    # Fill them in on a contact via edit form
    visit contact_path(contacts(:maya))
    click_link "Edit"
    assert_selector "h2", text: "Onboarding"

    fill_in "Campaign code", with: "SPRING26"
    fill_in "Seat count", with: "15"
    fill_in "Launch date", with: Date.new(2026, 8, 20)
    select "Priority", from: "Support plan"
    click_button "Update Contact"

    assert_selector "h1", text: "Maya Patel"
    assert_text "SPRING26"
    assert_text "15"
    assert_text "Aug 20"
    assert_text "Priority"

    # Inline click-to-edit in the rail via Turbo Frame
    click_link "SPRING26"
    fill_in "Campaign code", with: "AUTUMN26"
    click_button "Save"
    assert_text "AUTUMN26"
  end

  test "tagging a contact and filtering the list by tag with removable chip" do
    visit contact_path(contacts(:maya))
    click_link "Edit"
    fill_in "Tags", with: "key account, wholesale"
    click_button "Update Contact"

    assert_text "#key account"
    assert_text "#wholesale"

    click_link "Contacts"
    assert_link "Jordan Ellis"
    assert_link "Maya Patel"

    # Filter by tag using the Tag menu
    find("summary", text: "Tag").click
    within("details.menu[open]") do
      click_link "#key account"
    end

    assert_selector ".chip--filter", text: "Tag is key account"
    assert_link "Maya Patel"
    assert_no_link "Jordan Ellis"

    # Remove the filter chip
    find("a[aria-label='Remove tag filter']").click
    assert_no_selector ".chip--filter"
    assert_link "Jordan Ellis"
    assert_link "Maya Patel"
  end
end
