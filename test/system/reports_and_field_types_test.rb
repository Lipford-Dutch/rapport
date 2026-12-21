require "application_system_test_case"

class ReportsAndFieldTypesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "an owner sets stage probabilities and reads the reports" do
    deals(:pilot).update_columns(closed_at: 2.days.ago)
    deals(:spring_order).update_columns(closed_at: 3.days.ago)

    # With no probabilities there is no forecast to show, only where to set them.
    click_link "Reports"
    assert_no_selector "[data-metric='weighted-value']"
    click_link "Set stage probabilities"
    within "#pipeline_1" do
      fill_in "stage_probability_12", with: "50"
      click_button "Save stages"
    end
    assert_text "Saved the stages of Sales pipeline."

    click_link "Reports"
    assert_selector "h1", text: "Reports"
    assert_selector "[data-metric='open-value']", text: "$4,200.00"
    assert_selector "[data-metric='weighted-value']", text: "$2,100.00"
    assert_selector "[data-metric='win-rate']", text: "50%"
    assert_selector "[data-report='reasons']", text: "Chose another supplier"

    click_link "Last 12 months"
    assert_selector ".report-ranges a[aria-current='page']", text: "Last 12 months"
    assert_selector "[data-report='months'] tbody tr", count: 12
    select "Long pipeline", from: "Pipeline"
    assert_selector "[data-metric='open-value']", text: "$15,000.00"
    assert_selector ".report-ranges a[aria-current='page']", text: "Last 12 months"
  end

  test "an owner adds a multi-select and a checkbox and fills them in inline" do
    within(".sidebar") { click_link "Settings" }
    click_link "Custom fields"
    fill_in "Label", with: "Channels"
    fill_in "Key", with: "channels"
    select "Multi-select", from: "Type"
    fill_in "Select options", with: "Email\nPhone\nText"
    click_button "Add field"
    assert_text "Added Channels."

    fill_in "Label", with: "Opted in"
    fill_in "Key", with: "opted_in"
    select "Checkbox", from: "Type"
    click_button "Add field"
    assert_text "Added Opted in."

    visit contact_path(contacts(:jordan))
    find(".empty-fields__toggle").click
    find("a[aria-label='Edit Channels']").click
    within "turbo-frame[id='inline_custom:channels_contact_#{contacts(:jordan).id}']" do
      check "Email"
      check "Text"
      click_button "Save"
    end
    assert_selector ".choice", text: "Email"
    assert_selector ".choice", text: "Text"

    find("a[aria-label='Edit Opted in']").click
    within "turbo-frame[id='inline_custom:opted_in_contact_#{contacts(:jordan).id}']" do
      check "Yes"
      click_button "Save"
    end
    assert_selector ".checkbox-value--yes", text: "Yes"
    assert_equal({ "channels" => %w[Email Text], "opted_in" => "true" },
      contacts(:jordan).reload.custom_values.slice("channels", "opted_in"))
  end
end
