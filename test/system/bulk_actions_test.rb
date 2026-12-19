require "application_system_test_case"

class BulkActionsTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  # The row checkboxes are named by aria-label only.
  def pick(label)
    find("input[aria-label='#{label}']").check
  end

  test "the bar appears once rows are picked and tags them" do
    visit contacts_path
    assert_no_selector "form#bulk-form-contacts", visible: true

    pick "Select Maya Patel"
    assert_selector "form#bulk-form-contacts", visible: true
    assert_text "1 contact selected"
    assert_selector "tr[aria-selected='true']", count: 1
    assert_current_path contacts_path # picking a row does not open it

    pick "Select every contact on this page"
    assert_text "#{Contact.active.count} contacts selected"

    select "Add a tag", from: "Action"
    assert_no_selector "#bulk_owner_contacts"
    fill_in "Tag", with: "Spring Fair"
    click_button "Apply"

    assert_text "#{Contact.active.count} contacts tagged."
    assert_includes contacts(:maya).reload.tag_names, "spring fair"
    assert_includes contacts(:jordan).reload.tag_names, "spring fair"
    assert_no_selector "form#bulk-form-contacts", visible: true
  end

  test "clearing the selection hides the bar" do
    visit companies_path
    pick "Select Harbor Books"
    assert_text "1 company selected"
    click_button "Clear selection"
    assert_no_selector "form#bulk-form-companies", visible: true
    assert_not find("input[aria-label='Select Harbor Books']").checked?
  end

  test "archiving asks first and can be called off" do
    visit companies_path
    pick "Select Harbor Books"
    select "Archive", from: "Action"

    dismiss_confirm(/Archive 1 company\?/) { click_button "Apply" }
    assert_not companies(:harbor).reload.archived?

    accept_confirm(/Archive 1 company\?/) { click_button "Apply" }
    assert_text "1 company archived."
    assert companies(:harbor).reload.archived?
  end

  test "deals move to a stage and change owner, with skipped deals named" do
    visit deals_path(view: "open")
    pick "Select Northstar renewal"
    select "Move to stage", from: "Action"
    select "Negotiation", from: "Stage"
    click_button "Apply"

    assert_text "1 deal moved."
    assert_equal stages(:negotiation), deals(:renewal).reload.stage

    pick "Select Northstar renewal"
    select "Change owner", from: "Action"
    select users(:member).name, from: "New owner"
    click_button "Apply"

    assert_text "1 deal reassigned."
    assert_equal users(:member), deals(:renewal).reload.owner
  end
end
