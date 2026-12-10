require "test_helper"

class Rapport::Reports::SummaryTest < ActiveSupport::TestCase
  Summary = Rapport::Reports::Summary
  TODAY = Date.new(2026, 6, 15)

  setup do
    @pipeline = Pipeline.create!(key: "report", name: "Report pipeline", position: 9)
    @new = @pipeline.stages.create!(key: "new", name: "New", position: 0, probability: 10)
    @late = @pipeline.stages.create!(key: "late", name: "Late", position: 1, probability: 75)
    @open = @pipeline.stages.create!(key: "open", name: "Open", position: 2)
    @hidden = @pipeline.stages.create!(key: "parked", name: "Parked", position: 3, hidden: true)
  end

  def deal(stage, value, status: "open", closed_on: nil, reason: nil, archived: false)
    record = Deal.create!(name: "D#{value}", contact: contacts(:jordan), owner: users(:owner), pipeline: @pipeline, stage: stage, value: value)
    record.update_columns(status: status, closed_at: closed_on&.in_time_zone&.change(hour: 12), lost_reason: reason,
      archived_at: (Time.current if archived))
    record
  end

  def summary(range = "90d")
    Summary.new(pipeline: @pipeline, range: range, today: TODAY)
  end

  test "an unknown range falls back to 90 days" do
    assert_equal "90d", Summary.normalize_range("forever")
    assert_equal "12m", Summary.normalize_range("12m")
    assert_equal "Last 90 days", summary("bogus").range_label
  end

  test "open pipeline by stage with weighted forecast and a 100% fallback" do
    deal(@new, 1000)
    deal(@new, 1000)
    deal(@late, 2000)
    deal(@open, 4000)
    deal(@open, 999, archived: true)
    deal(@late, 5000, status: "won", closed_on: TODAY)

    report = summary
    assert_equal BigDecimal("8000"), report.open_value
    assert_equal 4, report.open_count
    # 2000 * 10% + 2000 * 75% + 4000 * 100% (no probability)
    assert_equal BigDecimal("5700"), report.weighted_value
    assert_equal [ @open ], report.unweighted_stages
    assert report.probabilities_set?

    rows = report.stage_rows
    assert_equal %w[New Late Open], rows.map { |r| r.stage.name }, "an empty hidden stage is left out"
    assert_equal [ 2, 1, 1 ], rows.map(&:count)
    assert_equal [ 0.25, 0.25, 0.5 ], rows.map(&:share)
  end

  test "a hidden stage holding deals is shown" do
    deal(@hidden, 100)
    assert_includes summary.stage_rows.map(&:stage), @hidden
  end

  test "won, lost and win rate count only deals closed in the period" do
    deal(@late, 3000, status: "won", closed_on: TODAY - 10)
    deal(@late, 1000, status: "won", closed_on: TODAY - 80)
    deal(@new, 500, status: "lost", closed_on: TODAY - 5, reason: "Price")
    deal(@new, 700, status: "lost", closed_on: TODAY - 200, reason: "Price")

    report = summary("30d")
    assert_equal [ 1, BigDecimal("3000") ], [ report.won_count, report.won_value ]
    assert_equal [ 1, BigDecimal("500") ], [ report.lost_count, report.lost_value ]
    assert_in_delta 0.5, report.win_rate

    report = summary("90d")
    assert_equal 2, report.won_count
    assert_in_delta 2.0 / 3, report.win_rate

    report = summary("all")
    assert_equal [ 2, 2 ], [ report.won_count, report.lost_count ]
  end

  test "win rate is nil with nothing closed" do
    assert_nil summary.win_rate
  end

  test "won and lost by month covers every month of the period" do
    deal(@late, 3000, status: "won", closed_on: Date.new(2026, 6, 1))
    deal(@late, 1000, status: "won", closed_on: Date.new(2026, 4, 20))
    deal(@new, 500, status: "lost", closed_on: Date.new(2026, 4, 2), reason: "Price")

    months = summary("90d").month_rows
    assert_equal [ Date.new(2026, 3, 1), Date.new(2026, 4, 1), Date.new(2026, 5, 1), Date.new(2026, 6, 1) ], months.map(&:month)
    april = months[1]
    assert_equal [ 1, BigDecimal("1000"), 1, BigDecimal("500") ], [ april.won_count, april.won_value, april.lost_count, april.lost_value ]
    assert_equal [ 0, 0 ], [ months[2].won_count, months[2].lost_count ]

    assert_equal 12, summary("12m").month_rows.size
    assert_equal Date.new(2025, 7, 1), summary("12m").month_rows.first.month
  end

  test "all time starts at the first closed month and keeps the latest 24" do
    deal(@late, 100, status: "won", closed_on: Date.new(2026, 2, 10))
    assert_equal Date.new(2026, 2, 1), summary("all").month_rows.first.month
    assert_not summary("all").months_truncated?

    deal(@late, 100, status: "won", closed_on: Date.new(2022, 1, 10))
    report = summary("all")
    assert_equal Summary::MAX_MONTHS, report.month_rows.size
    assert report.months_truncated?
    assert_equal 2, report.won_count, "the totals still count every month"
  end

  test "lost reasons are ranked, merged whatever the case" do
    deal(@new, 100, status: "lost", closed_on: TODAY, reason: "Price")
    deal(@new, 300, status: "lost", closed_on: TODAY, reason: "price ")
    deal(@new, 900, status: "lost", closed_on: TODAY, reason: "Timing")

    reasons = summary.lost_reasons
    assert_equal [ "Price", "Timing" ], reasons.map(&:reason)
    assert_equal [ 2, 1 ], reasons.map(&:count)
    assert_equal BigDecimal("400"), reasons.first.value
  end

  test "activity by member counts logged kinds in the period and leaves out system entries" do
    owner = users(:owner)
    member = users(:member)
    travel_to TODAY.in_time_zone.change(hour: 12) do
      subject = contacts(:jordan)
      Activity.where(occurred_at: Summary.new(pipeline: @pipeline, today: TODAY).period).delete_all
      2.times { Activity.create!(subject: subject, kind: "call", body: "Call", occurred_at: 1.day.ago, user: owner) }
      Activity.create!(subject: subject, kind: "note", body: "Note", occurred_at: 2.days.ago, user: owner)
      Activity.create!(subject: subject, kind: "meeting", body: "Meet", occurred_at: 3.days.ago, user: member)
      Activity.create!(subject: subject, kind: "message", body: "Old", occurred_at: 200.days.ago, user: member)
      Activity.create!(subject: subject, kind: "note", body: "Moved", occurred_at: 1.day.ago, user: owner, system_entry: true)
    end

    rows = summary.member_rows
    assert_equal [ owner.name, member.name ], rows.map(&:name)
    assert_equal({ "call" => 2, "note" => 1 }, rows.first.counts)
    assert_equal [ 3, 1 ], rows.map(&:total)
    assert_equal 4, summary.activity_total
  end

  test "the forecast groups open deals by the month they should close" do
    at = ->(record, date) { record.update_columns(expected_close_on: date) }
    at.(deal(@new, 1000), TODAY - 1)
    at.(deal(@new, 100), TODAY)
    at.(deal(@late, 200), Date.new(2026, 6, 30))
    at.(deal(@open, 400), Date.new(2026, 11, 30))
    at.(deal(@late, 800), Date.new(2026, 12, 1))
    deal(@new, 50)
    at.(deal(@late, 9999, status: "won", closed_on: TODAY), TODAY)
    at.(deal(@late, 8888, archived: true), TODAY)

    rows = summary.forecast_rows
    assert_equal [ "Past its date", "Jun 2026", "Jul 2026", "Aug 2026", "Sep 2026", "Oct 2026", "Nov 2026", "Later", "No date" ], rows.map(&:label)
    assert_equal [ 1, 2, 0, 0, 0, 0, 1, 1, 1 ], rows.map(&:count)
    assert_equal [ 1000, 300, 0, 0, 0, 0, 400, 800, 50 ], rows.map(&:value)
    # 100 * 10% + 200 * 75%; no probability counts in full
    assert_equal [ 100, 160, 0, 0, 0, 0, 400, 600, 5 ], rows.map(&:weighted)
    assert_equal summary.weighted_value, rows.sum(&:weighted)
    assert summary.forecast_dated?
  end

  test "the forecast shows only the months when every deal has one of them" do
    assert_equal 6, summary.forecast_rows.size
    assert_not summary.forecast_dated?
    deal(@new, 50)
    assert_not summary.forecast_dated?
  end

  # A deal's walk through the stages: [stage, days before TODAY] each.
  def walk(*steps, **options)
    record = deal(steps.first.first, 100, **options)
    record.stage_changes.delete_all
    steps.each_cons(2).to_a.unshift([ [ nil ], steps.first ]).each do |(from, *), (to, days_ago)|
      record.stage_changes.create!(from_stage: from, to_stage: to, changed_at: (TODAY - days_ago).in_time_zone.change(hour: 12))
    end
    record.update_columns(stage_id: steps.last.first.id)
    record
  end

  def conversion(range = "90d")
    summary(range).conversion_rows.to_h { |r| [ r.stage.key, [ r.reached, r.moved_on, r.seconds && (r.seconds / 1.day) ] ] }
  end

  test "stage conversion and time in stage come from the history" do
    walk([ @new, 30 ], [ @late, 20 ], [ @open, 5 ])                                           # new 10 days, late 15
    walk([ @new, 30 ], [ @open, 10 ])                                                         # new 20 days, skips late
    walk([ @new, 8 ])                                                                         # still there
    walk([ @new, 12 ], [ @late, 6 ], status: "won", closed_on: TODAY - 2)                     # new 6, late 4
    walk([ @late, 9 ], [ @new, 4 ], status: "lost", closed_on: TODAY - 1, reason: "Price")    # back, then lost: late 5, new 3

    assert_equal({ "new" => [ 5, 3, 9.75 ], "late" => [ 3, 2, 8.0 ], "open" => [ 2, 0, nil ] }, conversion)
    rates = summary.conversion_rows.map { |r| r.rate&.round(2) }
    assert_equal [ 0.6, 0.67, 0.0 ], rates
    assert summary.conversion_any?
  end

  test "renaming a stage, or hiding it, changes no figure" do
    walk([ @new, 30 ], [ @late, 20 ])
    before = conversion
    @new.update!(name: "Enquiry", hidden: true)
    @late.update!(name: "Nearly there")
    @pipeline.reload
    assert_equal before, conversion
    assert_equal [ "Enquiry", "Nearly there", "Open" ], summary.conversion_rows.map { |r| r.stage.name }
  end

  test "conversion counts only what happened in the period, each deal once, in this pipeline" do
    walk([ @new, 200 ], [ @late, 100 ], [ @new, 20 ], [ @late, 15 ], [ @new, 10 ])
    assert_equal [ 1, 1, 5.0 ], conversion["new"]
    # 80 days from the 100th day back to the 20th, and 5 days after that.
    assert_equal [ 1, 0, 42.5 ], conversion["late"], "back to an earlier stage is not moving on"
    assert_equal [ 0, 0, nil ], conversion("30d")["open"]

    archived = walk([ @new, 5 ])
    archived.update_columns(archived_at: Time.current)
    moved = walk([ @new, 5 ], [ stages(:lead), 3 ])
    moved.update_columns(pipeline_id: pipelines(:default).id)
    assert_equal 1, conversion["new"].first
    assert_equal({}, Summary.new(pipeline: nil, today: TODAY).conversion_rows.to_h { |r| [ r, r ] })
  end

  test "an empty history says so, and a closing dated before the deal was here never counts negative time" do
    assert_not summary.conversion_any?
    walk([ @new, 2 ], status: "won", closed_on: TODAY - 40)
    assert_equal [ 1, 1, 0.0 ], conversion["new"]
  end

  test "no pipeline reports nothing" do
    report = Summary.new(pipeline: nil, today: TODAY)
    assert_empty report.stage_rows
    assert_equal 0, report.open_value
    assert_nil report.win_rate
  end
end
