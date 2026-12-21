require "test_helper"

# Every report row links to the deals list behind it, and the list counts the
# same deals, for each period and owner.
class ReportDrillDownTest < ActionDispatch::IntegrationTest
  TODAY = Time.zone.local(2026, 2, 10, 12)

  setup do
    sign_in_as(users(:owner))
    owner = users(:owner)
    member = users(:member)
    travel_to TODAY do
      open = ->(name, stage, close, by) { Deal.create!(name: name, contact: contacts(:jordan), value: 100, pipeline: pipelines(:default), stage: stages(stage), owner: by, expected_close_on: close) }
      open.("Overdue", :lead, Date.new(2026, 2, 3), owner)
      open.("This month", :proposal, Date.new(2026, 2, 20), member)
      open.("Early this month", :proposal, Date.new(2026, 2, 1), owner)
      open.("Next month", :negotiation, Date.new(2026, 3, 31), owner)
      open.("Far off", :lead, Date.new(2027, 1, 5), member)
      closed = lambda do |name, status, at, by, reason = nil|
        deal = Deal.create!(name: name, contact: contacts(:jordan), value: 250, pipeline: pipelines(:default), stage: stages(:lead), owner: by)
        deal.update_columns(status: status, closed_at: at, lost_reason: reason)
      end
      # Late on a month's last day in the app's zone, which is the next day in UTC.
      closed.("Won late in December", "won", Time.zone.local(2025, 12, 31, 23, 30), owner)
      closed.("Won early January", "won", Time.zone.local(2026, 1, 2, 9), member)
      closed.("Lost on price", "lost", Time.zone.local(2026, 1, 20, 9), owner, "Price")
      closed.("Lost on price again", "lost", Time.zone.local(2026, 2, 2, 9), member, " price")
      closed.("Lost long ago", "lost", Time.zone.local(2025, 3, 2, 9), owner, "Timing")
      deals(:spring_order).update_columns(closed_at: Time.zone.local(2026, 2, 5, 10))
      deals(:pilot).update_columns(closed_at: Time.zone.local(2026, 1, 25, 10))
    end
  end

  # [aria-label, href] of every drill-down link on the report.
  def report_links(**query)
    get reports_path(**query)
    assert_response :success
    css_select("a.report-table__link").map { |a| [ a["aria-label"], a["href"] ] }
  end

  def list_count(href)
    get href
    assert_response :success
    css_select(".view-bar__count").first.text[/\d+/].to_i
  end

  test "each row's list counts what the row counts, for every period and owner" do
    travel_to TODAY do
      checked = 0
      [ {}, { owner: "me" }, { owner: users(:member).id } ].each do |owner|
        Rapport::Reports::Summary::RANGES.each_key do |range|
          report_links(range: range, **owner).each do |label, href|
            expected = label[/\A\d+/].to_i
            assert_equal expected, list_count(href), "#{label} (#{range}, #{owner}): #{href}"
            checked += 1
          end
        end
      end
      assert_operator checked, :>, 100
    end
  end

  test "the links name pipeline, status, stage, dates, reason and owner in the list's own grammar" do
    travel_to TODAY do
      links = report_links(range: "30d", owner: "me").to_h
      stage = Rack::Utils.parse_nested_query(URI(links.fetch("1 open deal in Lead")).query)
      assert_equal({ "pipeline" => "default", "view" => "open", "f" => [ "stage|eq|lead", "owner|eq|@me" ] }, stage)

      january = Rack::Utils.parse_nested_query(URI(links.fetch("2 deals lost in January 2026")).query)
      # The 30-day period starts on January 12, so the month's link starts there too.
      assert_equal [ "closed_at|gt|2026-01-11", "closed_at|lt|2026-02-01", "owner|eq|@me" ], january["f"]

      price = Rack::Utils.parse_nested_query(URI(links.fetch("1 deal lost: Price")).query)
      assert_equal [ "lost_reason|eq|Price", "closed_at|gt|2026-01-11", "owner|eq|@me" ], price["f"]

      member = report_links(owner: users(:member).id).to_h
      assert_includes member.fetch("1 open deal in Proposal"), CGI.escape("owner_email|eq|#{users(:member).email_address}")
    end
  end

  test "the owner filter applies to every section" do
    travel_to TODAY do
      get reports_path(range: "all", owner: users(:member).id)
      assert_select "#report-owner option[selected]", text: users(:member).name
      # The member's open deals: This month (100) and Far off (100).
      assert_select "[data-metric='open-value']", "$200.00"
      assert_select "[data-metric='won-value']", "$1,500.50"
      assert_select "[data-report='reasons'] th[scope='row']", count: 1, text: "price"
      Activity.create!(subject: contacts(:jordan), kind: "call", body: "Called", occurred_at: 1.day.ago, user: users(:owner))
      get reports_path(owner: "me")
      assert_select "[data-report='activity'] th[scope='row']", count: 1, text: users(:owner).name
      get reports_path(owner: users(:member).id)
      assert_select "[data-report='activity'] th[scope='row']", text: users(:owner).name, count: 0

      # A member no longer active, or nonsense, means everyone.
      get reports_path(owner: users(:deactivated_member).id)
      assert_select "#report-owner option[selected]", text: "Everyone"
    end
  end

  test "each table downloads as CSV with its rows as shown, in the workspace currency" do
    Rapport::Money.code = "EUR"
    travel_to TODAY do
      get reports_path(format: :csv, table: "stages", owner: "me")
      assert_response :success
      assert_equal "text/csv", response.media_type
      assert_match(/attachment; filename="report-stages-default-90d-2026-02-10.csv"/, response.headers["Content-Disposition"])
      rows = CSV.parse(response.body)
      assert_equal [ "Stage", "Deals", "Value", "Share", "Probability" ], rows.first
      assert_includes rows, [ "Qualified", "1", "4.200,00\u00A0€", "93%", "—" ]

      %w[forecast conversion months reasons activity].each do |table|
        get reports_path(format: :csv, table: table, range: "all")
        assert_response :success, table
      end
      get reports_path(format: :csv, table: "users")
      assert_response :not_found

      get reports_path
      assert_select "a[aria-label='Download Open pipeline by stage as CSV'][href=?]", reports_path(format: :csv, table: "stages")
    end
  end

  test "a reason that looks like a formula is quoted in the CSV" do
    deals(:pilot).update_columns(lost_reason: "=HYPERLINK(\"x\")", closed_at: 1.day.ago)
    get reports_path(format: :csv, table: "reasons")
    assert_includes CSV.parse(response.body).map(&:first), "'=HYPERLINK(\"x\")"
  end
end
