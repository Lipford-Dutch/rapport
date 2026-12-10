require "test_helper"

class DealStageChangeTest < ActiveSupport::TestCase
  setup do
    @deal = deals(:renewal) # Qualified
    @owner = users(:owner)
  end

  # [from, to, who, agent] of each step in a deal's history.
  def history(deal)
    deal.stage_changes.in_order.map { |c| [ c.from_stage&.key, c.to_stage.key, c.changed_by, c.agent_name ] }
  end

  test "a new deal's history starts at its first stage, when it was made" do
    deal = Deal.create!(name: "New", contact: contacts(:jordan), owner: @owner, stage: stages(:qualified))
    assert_equal [ [ nil, "qualified", nil, nil ] ], history(deal)
    assert_equal deal.created_at, deal.stage_changes.first.changed_at
  end

  test "each move is recorded with who made it and the agent they used" do
    freeze_time do
      @deal.advance!(by: users(:member), agent_name: "Scout")
      assert_equal Time.current, @deal.stage_changes.last.changed_at
    end
    @deal.move_to!(stages(:lead), by: @owner)
    @deal.update!(stage: stages(:proposal))
    assert_equal [ [ "qualified", "proposal", users(:member), "Scout" ], [ "proposal", "lead", @owner, nil ], [ "lead", "proposal", nil, nil ] ],
      history(@deal), "an attribution is for one move only"
  end

  test "a save, a win, or a move that goes nowhere or fails records nothing" do
    assert_no_difference -> { DealStageChange.count } do
      @deal.update!(name: "Renamed")
      @deal.move_to!(stages(:qualified), by: @owner)
      assert_raises(ActiveRecord::RecordInvalid) { @deal.move_to!(stages(:long_1), by: @owner) }
      @deal.win!(by: @owner)
      assert_raises(ActiveRecord::RecordInvalid) { @deal.move_to!(stages(:lead), by: @owner) }
    end
  end

  test "records made and moved through Rapport::Records carry the member and agent" do
    made = Rapport::Records.create("deal", { "name" => "By agent", "contact_id" => 201 }, actor: users(:member), agent_name: "Scout")
    Rapport::Records.move_deal(made[:id], stage: "proposal", actor: @owner, agent_name: "Scribe")
    Rapport::Records.advance_deal(made[:id], actor: @owner)
    assert_equal [ [ nil, "lead", users(:member), "Scout" ], [ "lead", "proposal", @owner, "Scribe" ], [ "proposal", "negotiation", @owner, nil ] ],
      history(Deal.find(made[:id]))
  end

  test "an import records the stage each deal starts in and the ones it moves, once" do
    csv = "external_id,name,contact_external_id,stage\nimp-1,Imported,cont-jordan,qualified\ndeal-renewal,Northstar renewal,cont-jordan,proposal\n"
    2.times do
      file = Rapport::Importer::CsvFile.parse(csv)
      report = Rapport::Importer::Runner.new(file, Rapport::Importer::Mapping.guess("Deal", file.headers), user: users(:member)).call
      assert report.ok?, report.error_lines.inspect
    end
    assert_equal [ [ nil, "qualified", users(:member), nil ] ], history(Deal.find_by!(external_id: "imp-1"))
    assert_equal [ [ "qualified", "proposal", users(:member), nil ] ], history(@deal)
  end

  test "history is never edited, goes with its deal, and keeps its stages" do
    @deal.move_to!(stages(:proposal), by: @owner)
    change = @deal.stage_changes.first
    assert_raises(ActiveRecord::ReadOnlyRecord) { change.update!(agent_name: "Someone else") }

    @deal.move_to!(stages(:lead), by: @owner)
    assert_not stages(:proposal).destroy
    @deal.activities.destroy_all
    assert_difference -> { DealStageChange.count }, -2 do
      @deal.destroy!
    end
  end
end

class DealStageChangeWebTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:member)) }

  test "a deal made, moved, advanced and dragged on the web is recorded under the signed-in member" do
    post deals_path, params: { deal: { name: "Web deal", contact_id: 201, stage_id: 11, value: "10" } }
    deal = Deal.find_by!(name: "Web deal")
    patch move_deal_path(deal), params: { stage_id: 12 }
    patch advance_deal_path(deal)
    patch deal_board_move_path(deal), params: { stage_id: 14 }, as: :turbo_stream

    assert_equal [ [ nil, 11 ], [ 11, 12 ], [ 12, 13 ], [ 13, 14 ] ], deal.stage_changes.in_order.pluck(:from_stage_id, :to_stage_id)
    assert_equal [ users(:member).id ], deal.stage_changes.distinct.pluck(:changed_by_id)
  end
end
