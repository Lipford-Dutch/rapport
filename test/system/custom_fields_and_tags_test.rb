require "application_system_test_case"

class CustomFieldsAndTagsTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "owner adds a field of each type and fills them in on a contact" do
    within(".sidebar") { click_link "Settings" }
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
    click_button "Save contact"

    assert_selector "h1", text: "Maya Patel"
    assert_text "SPRING26"
    assert_text "15"
    assert_text "Aug 20, 2026"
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
    click_button "Save contact"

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

  test "owner adds a field of each type to Deal and fills them in on a deal" do
    within(".sidebar") { click_link "Settings" }
    click_link "Custom fields"
    assert_selector "h1", text: "Custom fields"
    click_link "Deals"
    assert_selector "nav[aria-label='Record types'] a[aria-current='page']", text: "Deals"

    # Text
    fill_in "Label", with: "Contract code"
    fill_in "Key", with: "contract_code"
    select "Text", from: "Type"
    fill_in "Group", with: "Commercial"
    click_button "Add field"
    assert_text "Added Contract code."

    # Number
    fill_in "Label", with: "Term months"
    fill_in "Key", with: "term_months"
    select "Number", from: "Type"
    fill_in "Group", with: "Commercial"
    click_button "Add field"
    assert_text "Added Term months."

    # Date
    fill_in "Label", with: "Target close"
    fill_in "Key", with: "target_close"
    select "Date", from: "Type"
    fill_in "Group", with: "Commercial"
    click_button "Add field"
    assert_text "Added Target close."

    # Select
    fill_in "Label", with: "Billing cycle"
    fill_in "Key", with: "billing_cycle"
    select "Select", from: "Type"
    fill_in "Group", with: "Commercial"
    fill_in "Select options", with: "Monthly\nAnnual"
    click_button "Add field"
    assert_text "Added Billing cycle."

    visit deal_path(deals(:renewal))
    click_link "Edit"
    assert_selector "h2", text: "Commercial"

    fill_in "Contract code", with: "MSA-2026"
    fill_in "Term months", with: "12"
    fill_in "Target close", with: Date.new(2026, 11, 15)
    select "Annual", from: "Billing cycle"
    click_button "Save deal"

    assert_selector "h1", text: "Northstar renewal"
    assert_text "MSA-2026"
    assert_text "12"
    assert_text "Nov 15, 2026"
    assert_text "Annual"

    # Inline click-to-edit on the deal rail
    click_link "MSA-2026"
    fill_in "Contract code", with: "MSA-2027"
    click_button "Save"
    assert_text "MSA-2027"
  end

  test "tagging a deal and filtering deals by tag" do
    visit deal_path(deals(:long_deal))
    click_link "Edit"
    fill_in "Tags", with: "strategic"
    click_button "Save deal"

    assert_text "#strategic"

    visit deals_path(pipeline: "long")
    assert_link "Harbor catalog project"

    find("summary", text: "Tag").click
    within("details.menu[open]") do
      click_link "#strategic"
    end

    assert_selector ".chip--filter", text: "Tag is strategic"
    assert_link "Harbor catalog project"
    assert_no_link "Northstar renewal"

    find("a[aria-label='Remove tag filter']").click
    assert_no_selector ".chip--filter"
    assert_equal "long", find("#pipeline-picker").value
    assert_link "Harbor catalog project"
  end
end
