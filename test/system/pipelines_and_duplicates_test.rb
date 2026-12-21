require "application_system_test_case"

class PipelinesAndDuplicatesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  def stage_names
    all("#pipeline_1 .stage-editor__table tbody input[type='text']").map(&:value)
  end

  test "an owner edits a pipeline's stages without YAML" do
    within(".sidebar") { click_link "Settings" }
    click_link "Pipelines"
    assert_selector "h1", text: "Pipelines"
    assert_selector ".sidebar a[aria-current='page']", text: "Settings"
    assert_selector ".settings-nav a[aria-current='page']", text: "Pipelines"

    within "#pipeline_1" do
      fill_in "stage_name_11", with: "Enquiry"
      fill_in "stage_probability_11", with: "10"
      fill_in "stage_rotting_days_11", with: "7"
      click_button "Save stages"
    end
    assert_text "Saved the stages of Sales pipeline."
    assert_equal [ "Enquiry", 10, 7 ], stages(:lead).reload.values_at(:name, :probability, :rotting_days)

    # Moving a stage keeps what was typed and not yet saved.
    within "#pipeline_1" do
      fill_in "stage_probability_12", with: "30"
      find("button[aria-label='Move Proposal up']").click
    end
    assert_text "Moved Proposal up."
    assert_equal %w[Enquiry Proposal Qualified Negotiation], stage_names
    assert_equal 30, stages(:qualified).reload.probability

    # Enter in a field saves; it does not press the first stage's button.
    within("#pipeline_1") { find_field("stage_probability_13").send_keys("45", :enter) }
    assert_text "Saved the stages of Sales pipeline."
    assert_equal 45, stages(:proposal).reload.probability
    assert_equal %w[Enquiry Proposal Qualified Negotiation], stage_names

    within "#pipeline_1" do
      fill_in "New stage", with: "Signing"
      click_button "Add stage"
    end
    assert_text "Added Signing to Sales pipeline."
    assert_equal %w[Enquiry Proposal Qualified Negotiation Signing], stage_names

    find("#pipeline_1 button[aria-label='Hide Negotiation']").click
    assert_text "Hid Negotiation."
    assert_selector "#pipeline_1 .chip", text: "Hidden"
    visit deal_board_path
    assert_selector ".board-column", count: 4
    assert_no_selector ".board-column", text: "Negotiation"
  end

  test "the stage editor fits a phone" do
    page.driver.browser.manage.window.resize_to(390, 844)
    visit pipelines_path
    assert_selector "#pipeline_1 button[aria-label='Move Lead down']"
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  test "typing an email or a company that is already here shows a quiet link, and saving still works" do
    visit new_contact_path
    fill_in "First name", with: "Jordan"
    fill_in "Email", with: "JORDAN@northstar.example"
    fill_in "Phone", with: "555-0123"
    assert_selector ".duplicate-note", text: "There is already a contact with this email: Jordan Ellis."
    fill_in "Email", with: "someone.else@northstar.example"
    fill_in "Phone", with: "555-0124"
    assert_no_selector ".duplicate-note"
    fill_in "Email", with: "jordan@northstar.example"
    fill_in "Phone", with: "555-0125"
    assert_selector ".duplicate-note a", text: "Jordan Ellis"
    assert_field "First name", with: "Jordan"

    click_button "Add contact"
    assert_text "Contact created."
    assert_selector ".duplicate-note", text: "There was already a contact with this email"

    visit new_company_path
    fill_in "Name", with: "North Star"
    fill_in "Website", with: "https://www.northstar.example/about"
    fill_in "Phone", with: "555-0126"
    assert_selector ".duplicate-note a", text: "Northstar Supply"
  end

  test "an expected close date is set in place and shows in the forecast" do
    visit deal_path(deals(:renewal))
    find("a[aria-label='Edit Expected close']").click
    date = Date.current.end_of_month
    within "turbo-frame[id='inline_expected_close_on_deal_301']" do
      fill_in "Expected close", with: date
      click_button "Save"
    end
    assert_selector "a[aria-label='Edit Expected close'] time", text: date.strftime("%b %-d, %Y")

    visit reports_path
    within("[data-report='forecast']") { assert_selector "tr", text: /#{date.strftime("%b %Y")}\s+1\s+\$4,200\.00/ }
  end
end
