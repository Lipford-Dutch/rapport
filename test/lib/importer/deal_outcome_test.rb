require "test_helper"

# Optional status, lost_reason and closed_on columns on a deals import.
class Rapport::Importer::DealOutcomeTest < ActiveSupport::TestCase
  include Rapport::Importer

  HEADER = "external_id,name,contact_external_id,pipeline,stage,status,lost_reason,closed_on\n".freeze

  def import(rows, preview: false)
    file = CsvFile.parse(HEADER + rows)
    mapping = Mapping.guess("Deal", file.headers)
    (preview ? Preview : Runner).new(file, mapping, user: users(:owner)).call
  end

  test "won and lost rows close through the deal's own methods, with the closing date and the timeline entry" do
    report = import(<<~CSV)
      out-1,Won deal,cont-jordan,long,step-3,won,,2026-11-02
      out-2,Lost deal,cont-jordan,default,qualified,lost,Chose another supplier,2026-11-05
      out-3,Open deal,cont-jordan,default,lead,open,,
    CSV
    assert report.ok?, report.error_lines.inspect
    won = Deal.find_by!(external_id: "out-1")
    lost = Deal.find_by!(external_id: "out-2")
    assert_equal [ "won", "long", "step-3", Date.new(2026, 11, 2) ], [ won.status, won.pipeline.key, won.stage.key, won.closed_at.to_date ]
    assert_equal [ "lost", "Chose another supplier", Date.new(2026, 11, 5) ], [ lost.status, lost.lost_reason, lost.closed_at.to_date ]
    assert won.activities.exists?(body: "Marked as won")
    assert lost.activities.exists?(body: "Marked as lost: Chose another supplier")
    assert Deal.find_by!(external_id: "out-3").open?
  end

  test "importing the same outcome again changes nothing; a new outcome reopens and closes again" do
    import("out-1,Deal,cont-jordan,,,lost,Too expensive,2026-11-05\n")
    deal = Deal.find_by!(external_id: "out-1")
    assert_no_difference -> { Activity.count } do
      assert import("out-1,Deal,cont-jordan,,,lost,Too expensive,2026-11-05\n").ok?
    end

    assert import("out-1,Deal,cont-jordan,,,won,,2026-11-09\n").ok?
    assert_equal [ "won", nil, Date.new(2026, 11, 9) ], [ deal.reload.status, deal.lost_reason, deal.closed_at.to_date ]
  end

  test "bad outcomes are row errors with their line, in the preview too" do
    rows = <<~CSV
      out-1,No reason,cont-jordan,,,lost,,
      out-2,Bad status,cont-jordan,,,maybe,,
      out-3,Bad date,cont-jordan,,,won,,someday
      out-4,Open with date,cont-jordan,,,open,,2026-11-01
    CSV
    [ true, false ].each do |preview|
      report = import(rows, preview: preview)
      assert_equal [
        "line 2: a lost deal needs a lost_reason",
        "line 3: status must be open, won or lost, not maybe",
        "line 4: closed_on must be a date (YYYY-MM-DD), not someday",
        "line 5: closed_on needs a status of won or lost"
      ], report.error_lines
    end
    assert_not Deal.exists?(external_id: %w[out-1 out-2 out-3 out-4])
  end

  test "an export of closed deals imports back with the same outcome" do
    deals(:renewal).lose!(reason: "Budget cut", by: users(:owner))
    csv = Export.new("Deal", Deal.where(id: deals(:renewal).id)).to_csv
    assert_match "lost_reason", csv.lines.first
    deals(:renewal).reopen!(by: users(:owner))

    file = CsvFile.parse(csv)
    report = Runner.new(file, Mapping.guess("Deal", file.headers), user: users(:owner)).call
    assert report.ok?, report.error_lines.inspect
    assert_equal [ "lost", "Budget cut" ], deals(:renewal).reload.values_at(:status, :lost_reason)
  end

  test "a row for an archived deal that would move or close it is refused whole" do
    deal = deals(:archived_deal)
    deal.update_columns(external_id: "arch-1")
    stage_before = deal.stage.key

    report = import(<<~CSV)
      arch-1,Cedar Mill expansion,cont-jordan,default,negotiation,won,,2026-11-02
    CSV
    assert_not report.ok?
    assert_match "archived; restore it first", report.error_lines.inspect
    deal.reload
    assert_equal [ stage_before, "open" ], [ deal.stage.key, deal.status ]
  end

  test "a row whose status, reason and closing date already match is unchanged and writes nothing" do
    rows = <<~CSV
      same-1,Won deal,cont-jordan,long,step-3,won,,2026-11-02
      same-2,Lost deal,cont-jordan,default,qualified,lost,Chose another supplier,2026-11-05
      same-3,Open deal,cont-jordan,default,lead,open,,
    CSV
    assert import(rows).ok?
    stamps = Deal.where(external_id: %w[same-1 same-2 same-3]).order(:id).pluck(:updated_at)

    assert_no_difference -> { Activity.count } do
      report = import(rows)
      assert_equal [ 0, 0, 3 ], [ report.created, report.updated, report.unchanged ]
      preview = import(rows, preview: true)
      assert_equal [ 0, 0, 3 ], [ preview.created, preview.updated, preview.unchanged ]
    end
    assert_equal stamps, Deal.where(external_id: %w[same-1 same-2 same-3]).order(:id).pluck(:updated_at)

    report = import(rows.sub("2026-11-02", "2026-11-03"))
    assert_equal [ 0, 1, 2 ], [ report.created, report.updated, report.unchanged ]
  end
end
