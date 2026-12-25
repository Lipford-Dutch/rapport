require "application_system_test_case"

# The pipeline is one select in the heading of the deals list, the board and
# the new-deal form, and each pipeline offers the views that belong to it.
class DealPipelineSelectTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    page.driver.browser.manage.window.resize_to(1280, 900)
  end

  teardown { page.driver.browser.manage.window.resize_to(1400, 900) }

  test "deals have one row of tabs and the pipeline as a select in the heading, on the list, the board and the form" do
    visit deals_path
    assert_selector ".view-tabs", count: 1
    assert_selector ".view-tabs a", text: "Open"
    assert_selector ".page-heading #pipeline-picker"
    select "Long pipeline", from: "Pipeline"
    assert_link "Harbor catalog project"
    assert_current_path(/pipeline=long/)

    click_link "Board"
    # The list has the same select showing the same pipeline, so only the
    # columns say the board has replaced it; choosing on the list stays there.
    assert_selector ".board-column", count: 12
    assert_equal "long", find(".page-heading #pipeline-picker").value
    select "Sales pipeline", from: "Pipeline"
    assert_current_path(/pipeline=default/)
    assert_no_selector ".page-heading__sub"
    assert_selector ".board-column", count: 4

    visit new_deal_path
    within(".page-heading") { select "Long pipeline", from: "Pipeline" }
    assert_current_path(/pipeline=long/)
    assert_select "Stage", with_options: [ "Step 1" ]
  end

  test "on a phone the pipeline is the same select" do
    page.driver.browser.manage.window.resize_to(390, 844)
    visit deals_path
    assert_selector ".page-heading #pipeline-picker", visible: true
    select "Long pipeline", from: "Pipeline"
    assert_current_path(/pipeline=long/)
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  end

  test "with one pipeline there is no select" do
    deals(:long_deal).win!(by: users(:owner))
    pipelines(:long).archive!
    visit deals_path
    assert_no_selector "#pipeline-picker"
    visit deal_board_path
    assert_no_selector "#pipeline-picker"
  end

  test "the Views menu and the sidebar offer a pack's deal views on its own pipeline only" do
    pipelines(:long).update!(pack_name: "trade")
    SavedView.create!(shared: true, record_type: "Deal", name: "Trade floor", pack_name: "trade")
    SavedView.create!(shared: false, created_by: users(:owner), record_type: "Deal", name: "My long ones")

    visit deals_path
    find(".view-switcher__menu > summary").click
    within(".view-switcher__menu") do
      assert_link "My long ones"
      assert_no_link "Trade floor"
    end
    within(".sidebar-views") { assert_no_link "Trade floor" }

    visit deals_path(pipeline: "long")
    find(".view-switcher__menu > summary").click
    within(".view-switcher__menu") { assert_link "Trade floor" }
    within(".sidebar-views") { assert_link "Trade floor" }

    visit deal_board_path
    within(".sidebar-views") { assert_no_link "Trade floor" }
    visit deal_board_path(pipeline: "long")
    within(".sidebar-views") { click_link "Trade floor" }
    assert_equal "long", find("#pipeline-picker").value
    assert_link "Harbor catalog project"
  end
end
