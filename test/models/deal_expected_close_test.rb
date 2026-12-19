require "test_helper"

class DealExpectedCloseTest < ActiveSupport::TestCase
  setup do
    @renewal = deals(:renewal)
    @long = deals(:long_deal)
  end

  def ids(filters = [], sort: nil)
    Rapport::Views::Query.new(record_type: "Deal", filters: filters, sort: sort).relation.pluck(:id)
  end

  test "takes a date and refuses anything else, rather than dropping it" do
    @renewal.update!(expected_close_on: "2026-06-30")
    assert_equal Date.new(2026, 6, 30), @renewal.reload.expected_close_on
    @renewal.update!(expected_close_on: "")
    assert_nil @renewal.reload.expected_close_on

    [ "soon", "06/30/2026", "01/02/2026", "2026-02-31", "June 30" ].each do |bad|
      @renewal.expected_close_on = bad
      assert_not @renewal.valid?, bad
      assert_equal [ "must be a valid date (YYYY-MM-DD)" ], @renewal.errors[:expected_close_on]
    end
  end

  test "sorts by it with undated deals last either way" do
    @renewal.update!(expected_close_on: "2026-06-30")
    @long.update!(expected_close_on: "2026-05-01")
    assert_equal [ 305, 301 ], Deal.active.sorted_by("expected_close_on", "asc").limit(2).pluck(:id)
    assert_equal [ 301, 305 ], Deal.active.sorted_by("expected_close_on", "desc").limit(2).pluck(:id)
  end

  test "a view filters on it, with @today, and one that is no date matches nothing" do
    travel_to Time.utc(2026, 6, 10, 12) do
      @renewal.update!(expected_close_on: "2026-06-10")
      @long.update!(expected_close_on: "2026-06-18")
      { [ "eq", "2026-06-10" ] => [ 301 ], [ "eq", "@today" ] => [ 301 ], [ "gt", "@today" ] => [ 305 ], [ "lt", "@today+8" ] => [ 301 ],
        [ "lt", "2026-06-10" ] => [], [ "is_present", nil ] => [ 301, 305 ], [ "contains", "2026-06" ] => [ 301, 305 ],
        [ "eq", "soon" ] => [], [ "gt", "soon" ] => [] }.each do |(op, value), expected|
        assert_equal expected, ids([ { "field" => "expected_close_on", "op" => op, "value" => value }.compact ], sort: { "field" => "name", "direction" => "desc" }).sort, "#{op} #{value}"
      end
      assert_not_includes ids([ { "field" => "expected_close_on", "op" => "is_empty" } ]), 301
      assert_includes ids([ { "field" => "expected_close_on", "op" => "not_eq", "value" => "2026-06-10" } ]), 302
    end
  end

  test "a saved view can show it, sort by it, filter on it and group by it" do
    view = SavedView.new(shared: true, record_type: "Deal", name: "Closing", columns: %w[name expected_close_on], group_by: "expected_close_on",
      sort: { "field" => "expected_close_on", "direction" => "asc" }, filters: [ { "field" => "expected_close_on", "op" => "lt", "value" => "@today+7" } ])
    assert view.valid?, view.errors.full_messages.to_sentence

    @renewal.update!(expected_close_on: "2026-06-30")
    grouping = view.grouping
    scope = grouping.order(Deal.active.open)
    groups = grouping.groups(scope, scope.to_a)
    assert_equal [ [ Date.new(2026, 6, 30), 1, 4200 ], [ nil, 1, 15_000 ] ], groups.map { |g| [ g.key, g.count, g.total ] }
  end

  test "Records, and so the CLI and MCP, read and write it" do
    made = Rapport::Records.create("deal", { "name" => "Dated", "contact_id" => 201, "expected_close_on" => "2026-09-01" }, actor: users(:owner))
    assert_equal "2026-09-01", made[:expected_close_on]
    assert_equal "2026-10-01", Rapport::Records.update("deal", made[:id], { "expected_close_on" => "2026-10-01" }, actor: users(:owner))[:expected_close_on]
    assert_nil Rapport::Records.update("deal", made[:id], { "expected_close_on" => nil }, actor: users(:owner))[:expected_close_on]
    error = assert_raises(Rapport::Records::ValidationError) { Rapport::Records.update("deal", made[:id], { "expected_close_on" => "next week" }, actor: users(:owner)) }
    assert_match "must be a valid date (YYYY-MM-DD)", error.message

    %i[create update].each { |mode| assert_match "expected_close_on (YYYY-MM-DD)", Rapport::Mcp::SchemaBuilder.standard_fields_summary(mode) }
    assert_no_match(/stage_id/, Rapport::Mcp::SchemaBuilder.standard_fields_summary(:update))
  end

  test "exports to CSV and imports back, from an older export too" do
    @renewal.update!(expected_close_on: "2026-06-30")
    csv = Rapport::Importer::Export.new("Deal", Deal.where(id: 301)).to_csv
    assert_equal "2026-06-30", CSV.parse(csv, headers: true).first["expected_close_on"]

    [ csv, csv.sub("expected_close_on", "custom.expected_close_on"), csv.sub("expected_close_on", "Close Date").sub("2026-06-30", "2026-06-30 00:00:00") ].each do |text|
      @renewal.update!(expected_close_on: nil)
      file = Rapport::Importer::CsvFile.parse(text)
      report = Rapport::Importer::Runner.new(file, Rapport::Importer::Mapping.guess("Deal", file.headers), user: users(:owner)).call
      assert report.ok?, report.error_lines.inspect
      assert_equal Date.new(2026, 6, 30), @renewal.reload.expected_close_on
    end

    file = Rapport::Importer::CsvFile.parse("external_id,expected_close_on\ndeal-renewal,someday\n")
    report = Rapport::Importer::Runner.new(file, Rapport::Importer::Mapping.guess("Deal", file.headers), user: users(:owner)).call
    assert_equal [ "line 2: Expected close on must be a valid date (YYYY-MM-DD)" ], report.error_lines
  end
end

class DealExpectedCloseWebTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:member)) }

  test "the form, the rail, inline editing and the list carry it" do
    get new_deal_path
    assert_select "input[type='date'][name='deal[expected_close_on]']"
    post deals_path, params: { deal: { name: "Dated", contact_id: 201, stage_id: 11, expected_close_on: "2026-09-01" } }
    deal = Deal.find_by!(name: "Dated")
    get deal_path(deal)
    assert_select "dd a[aria-label='Edit Expected close'] time[datetime='2026-09-01']", "Sep 1, 2026"

    get edit_deal_path(deal, field: "expected_close_on"), headers: { "Turbo-Frame" => "x" }
    assert_select "input[type='date'][name='deal[expected_close_on]'][value='2026-09-01']"
    patch deal_path(deal), params: { inline_field: "expected_close_on", deal: { expected_close_on: "2026-02-31" } }, headers: { "Turbo-Frame" => "x" }
    assert_response :unprocessable_entity
    assert_select ".field--error .hint", text: "must be a valid date (YYYY-MM-DD)"
    patch deal_path(deal), params: { inline_field: "expected_close_on", deal: { expected_close_on: "2026-10-01" } }
    assert_equal Date.new(2026, 10, 1), deal.reload.expected_close_on

    get deals_path(sort: "expected_close_on", dir: "asc")
    assert_select "th[aria-sort='ascending']", text: /Expected close/
    assert_equal [ "Dated", "Northstar renewal" ], css_select("a.table__name").map(&:text)
    get deals_path(view: "won")
    assert_select "th", text: /Expected close/, count: 0
    get deals_path(format: :csv)
    assert_match "2026-10-01", response.body
  end

  test "a grouped view labels its groups with the date" do
    deals(:renewal).update!(expected_close_on: "2026-06-30")
    view = SavedView.create!(shared: true, record_type: "Deal", name: "By close", group_by: "expected_close_on", columns: %w[expected_close_on])
    get deals_path(saved_view: view.key)
    assert_select ".table__group-value", text: "Jun 30, 2026"
    assert_select "th", text: /Expected close/
  end
end
