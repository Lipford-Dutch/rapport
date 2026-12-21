require "test_helper"

class ReportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "shows the summary, stage table, months, lost reasons and activity" do
    stages(:lead).update!(probability: 20)
    travel_to Time.zone.local(2026, 2, 10, 12) do
      deals(:spring_order).update_columns(closed_at: 3.days.ago)
      deals(:pilot).update_columns(closed_at: 5.days.ago)
      Activity.create!(subject: contacts(:jordan), kind: "call", body: "Called", occurred_at: 1.day.ago, user: users(:member))

      get reports_path
      assert_response :success
    end

    assert_select "h1", "Reports"
    assert_select ".nav a[aria-current='page']", text: /Reports/
    assert_select ".report-ranges a[aria-current='page']", "Last 90 days"
    # Open: only the renewal (Qualified, 4200); the archived deal is left out.
    assert_select "[data-metric='open-value']", "$4,200.00"
    # Qualified has no probability, so it counts at 100%.
    assert_select "[data-metric='weighted-value']", "$4,200.00"
    assert_select ".report-metric__note", text: /Qualified has no probability and counts at 100%/
    assert_select "[data-metric='won-value']", "$1,250.50"
    assert_select "[data-metric='win-rate']", "50%"
    assert_select "[data-report='stages'] th[scope='row']", text: "Lead"
    assert_select "[data-report='stages'] svg.report-bar", minimum: 1
    assert_select "[data-report='months'] tbody tr", 4
    assert_select "[data-report='reasons'] th[scope='row']", "Chose another supplier"
    assert_select "[data-report='activity'] th[scope='row']", users(:member).name
  end

  test "range and pipeline come from the URL; an unknown range is 90 days" do
    get reports_path(range: "12m", pipeline: "long")
    assert_response :success
    assert_select ".report-ranges a[aria-current='page']", "Last 12 months"
    assert_select "select#pipeline-picker option[selected]", "Long pipeline"
    assert_select "[data-metric='open-value']", "$15,000.00"
    assert_select "[data-report='months'] tbody tr", 12
    # A member, who cannot set them, is told why there is no weighted forecast.
    assert_select "[data-metric='weighted-value']", 0
    assert_select "[data-metric='weighted-setup']", text: /No stage of this pipeline has a probability yet.*An owner can set them/m
    assert_select "[data-metric='weighted-setup'] a", 0

    get reports_path(range: "nope")
    assert_select ".report-ranges a[aria-current='page']", "Last 90 days"
  end

  test "with no probabilities an owner is pointed at the stage editor instead of a copy of the open total" do
    sign_in_as(users(:owner))
    get reports_path
    assert_select "[data-metric='weighted-value']", 0
    assert_select "[data-metric='weighted-setup'] a[href='#{pipelines_path(anchor: "pipeline_1")}']", "Set stage probabilities"

    stages(:lead).update!(probability: 0)
    get reports_path
    assert_select "[data-metric='weighted-value']", "$4,200.00"
    assert_select "[data-metric='weighted-setup']", 0
  end

  test "forecasts by close month and shows how deals move through the stages" do
    get reports_path
    assert_select "p.muted", text: /No open deal has an expected close date yet/
    assert_select "p.muted", text: "No deal moved through this pipeline in this period."

    deals(:renewal).update!(expected_close_on: Date.current + 1)
    deals(:renewal).move_to!(stages(:proposal), by: users(:owner))
    get reports_path
    assert_select "[data-report='forecast'] tbody tr", 6
    assert_select "[data-report='forecast'] th", text: "Weighted", count: 0
    assert_select "[data-report='conversion'] th[scope='row']", "Proposal"
    assert_select "[data-report='conversion'] tbody tr:nth-child(3) td.num", "1"

    stages(:proposal).update!(probability: 50, name: "Offer")
    get reports_path
    assert_select "[data-report='forecast'] td", "$2,100.00"
    assert_select "[data-report='conversion'] th[scope='row']", "Offer"
  end

  test "empty sections say so" do
    get reports_path(range: "30d", pipeline: "long")
    assert_select "[data-metric='win-rate']", "—"
    assert_select "p.muted", text: "No deals were lost in this period."
  end
end
