require "application_system_test_case"

class PipelinesReportsCurrencyTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "an owner adds a pipeline in the app, renames it and makes it the main one" do
    visit pipelines_path
    within "#new-pipeline" do
      fill_in "Name", with: "Renewals"
      fill_in "First stages, one per line", with: "Due\nQuoted\nSigned"
      click_button "Add pipeline"
    end
    assert_text "Added the pipeline Renewals."
    pipeline = Pipeline.find_by!(key: "renewals")
    within "#pipeline_#{pipeline.id}" do
      assert_text "made in rapport"
      assert_equal %w[Due Quoted Signed], all(".stage-editor__table tbody input[type='text']").map(&:value)
      fill_in "Pipeline name", with: "Contract renewals"
      click_button "Save stages"
    end
    assert_text "Saved Contract renewals and its stages."
    assert_equal [ "Contract renewals", "renewals" ], pipeline.reload.values_at(:name, :key)

    find("button[aria-label='Make Contract renewals the main pipeline']").click
    assert_text "Contract renewals is now the main pipeline."
    visit deal_board_path
    assert_selector "#pipeline-picker option[selected]", text: "Contract renewals"
    assert_selector ".board-column", count: 3
  end

  test "each report row opens a list with as many deals as it counts, for everyone or one owner" do
    deals(:pilot).update_columns(closed_at: 2.days.ago)
    deals(:spring_order).update_columns(closed_at: 3.days.ago)
    deals(:renewal).update_columns(expected_close_on: Date.current + 3)

    visit reports_path
    assert_selector "h1", text: "Reports"
    labels = all("a.report-table__link").map { |link| link["aria-label"] }
    assert_operator labels.size, :>=, 8
    labels.each do |label|
      visit reports_path
      find("a.report-table__link[aria-label='#{label}']").click
      assert_selector "h1", text: "Deals"
      assert_selector ".view-bar__count", text: /\A#{label[/\A\d+/]} deals?\z/
    end

    visit reports_path
    select users(:member).name, from: "Deals of"
    assert_selector "#report-owner option[selected]", text: users(:member).name
    assert_selector "[data-metric='open-value']", text: "$0.00"
    assert_selector "[data-metric='won-value']", text: "$1,250.50"
    find("a.report-table__link[aria-label^='1 deal won in']").click
    assert_selector ".view-bar__count", text: "1 deal"
    assert_text "Harbor spring order"
  end

  test "a currency chosen in General settings writes every amount" do
    visit pipelines_path
    within(".settings-nav") { click_link "General" }
    assert_selector "h1", text: "General"
    assert_selector ".settings-nav a[aria-current='page']", text: "General"
    select "Euro (EUR)", from: "Currency"
    click_button "Save settings"
    assert_text "Amounts are now written in Euro (EUR)."

    # The browser may report the no-break space as a plain one.
    euros = /4\.200,00[[:space:]]€/
    visit deals_path
    assert_selector "td[data-label='Value']", text: euros
    click_link "Northstar renewal"
    assert_selector "h1", text: "Northstar renewal"
    assert_text euros
    visit deal_board_path
    assert_selector ".deal__amount", text: euros
    visit reports_path
    assert_selector "[data-metric='open-value']", text: euros
    assert_no_text "$4,200.00"
  end
end
