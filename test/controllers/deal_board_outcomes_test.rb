require "test_helper"

# The board's owner filter, its Won and Lost actions and the empty board (#116).
class DealBoardOutcomesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
    @deal = deals(:renewal)
    @sams = Deal.create!(name: "Sam's deal", contact: contacts(:maya), owner: users(:member), stage: stages(:qualified), value: 1000)
  end

  test "the owner filter narrows cards, counts and totals and stays in the URL" do
    get deal_board_path
    assert_select "#column_stage_12 .board-column__count", "2 deals"
    assert_select "select#owner-picker option", text: "Everyone"
    assert_select "select#owner-picker option[value='me']", text: "Mine"
    assert_select "select#owner-picker option[value='#{users(:member).id}']", text: "Sam Chen"
    assert_select "select#owner-picker option[value='#{users(:owner).id}']", 0, "the signed-in member is Mine"
    assert_select "select#owner-picker option[value='#{users(:deactivated_member).id}']", 0

    get deal_board_path(owner: "me")
    assert_select "select#owner-picker option[selected][value='me']"
    assert_select "#column_stage_12 .board-column__count", "1 deal"
    assert_select "#column_stage_12 .board-column__total", "$4,200.00"
    assert_select "#card_deal_#{@sams.id}", 0
    assert_select "#card_deal_301 form[data-board-move] input[name='owner'][value='me']"

    get deal_board_path(owner: users(:member).id)
    assert_select "#column_stage_12 .board-column__count", "1 deal"
    assert_select "#column_stage_12 .board-column__total", "$1,000.00"
    assert_select "#card_deal_301", 0

    get deal_board_path(owner: users(:owner).id)
    assert_select "select#owner-picker option[selected][value='me']"
  end

  test "the owner filter keeps the pipeline, and the pipeline select keeps the owner" do
    get deal_board_path(pipeline: "long", owner: "me")
    assert_select "form.owner-picker input[type='hidden'][name='pipeline'][value='long']"
    assert_select "form.pipeline-picker input[type='hidden'][name='owner'][value='me']"
  end

  test "a move under the owner filter redraws the columns with the same filter" do
    patch deal_board_move_path(@deal), params: { stage_id: stages(:negotiation).id, owner: "me" }, as: :turbo_stream
    assert_select "turbo-stream[target='column_stage_12'] template .board-column__count", "0 deals"
    assert_select "turbo-stream[target='board_status'] template", text: "Moved Northstar renewal to Negotiation."
    assert_select "turbo-stream[target='column_stage_14'] template #card_deal_301 .deal__name[data-board-target='focus']"

    patch deal_board_move_path(@deal), params: { stage_id: stages(:lead).id, owner: "me" }
    assert_redirected_to deal_board_path(owner: "me")
  end

  test "won from the board closes the deal, takes it off and focuses the column it left" do
    patch deal_board_move_path(@deal), params: { outcome: "won" }, as: :turbo_stream
    assert_response :success
    assert @deal.reload.won?
    assert_select "turbo-stream[target='column_stage_12'] template" do
      assert_select "#card_deal_301", 0
      assert_select "h2[data-board-target='focus'][tabindex='-1']", "Qualified"
    end
    assert_select "turbo-stream[target='board_status'] template", text: "Marked Northstar renewal as won."
    assert @deal.activities.exists?(body: "Marked as won")
  end

  test "lost from the board needs a reason and keeps it" do
    patch deal_board_move_path(@deal), params: { outcome: "lost", lost_reason: "  " }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[target='board_status'] template", text: /Lost reason can't be blank/
    assert @deal.reload.open?

    patch deal_board_move_path(@deal), params: { outcome: "lost", lost_reason: "Went quiet" }, as: :turbo_stream
    assert_response :success
    assert @deal.reload.lost?
    assert_equal "Went quiet", @deal.lost_reason
  end

  test "the card menu offers the same Won and Lost as the drop zones, with suggested reasons" do
    Deal.create!(name: "Old", contact: contacts(:maya), owner: users(:owner), stage: stages(:lead)).lose!(reason: "price ")
    get deal_board_path
    assert_select ".board-outcomes[hidden] .board-outcome[data-outcome='won']"
    assert_select ".board-outcomes[hidden] .board-outcome[data-outcome='lost']"
    assert_select "#card_deal_301 form[data-board-outcome='won'] input[name='outcome'][value='won']"
    assert_select "#card_deal_301 form[data-board-outcome='lost'] input[name='lost_reason'][required][list='lost-reasons']"
    assert_select "datalist#lost-reasons option[value='price']"
    assert_select "datalist#lost-reasons option[value='Chose another supplier']"
    assert_select "dialog.board-dialog input#board-lost-reason[required][list='lost-reasons']"
  end

  test "a card shows its owner as the avatar alone, named for screen readers" do
    get deal_board_path
    assert_select "#card_deal_301 .deal__owner[title='Owner: Alex Rivera'] .avatar--xs"
    assert_select "#card_deal_301 .deal__owner .sr-only", "Owner: Alex Rivera"
    assert_select "#card_deal_301 .deal__owner-name", 0
  end

  test "an empty board shows every column open, and the first offers to add a deal" do
    Deal.where(pipeline: pipelines(:default)).update_all(archived_at: Time.current)
    get deal_board_path
    assert_select ".board-column.is-collapsed", 0
    assert_select ".board-column__toggle", 0
    assert_select ".board-column__empty", text: "No deals yet.", count: 4
    assert_select ".board-column:first-child a.board-column__add[href='#{new_deal_path}']", text: "Add a deal"
    assert_select "a.board-column__add", 1
  end

  test "winning the last deal on the board leaves every column open" do
    @sams.archive!
    patch deal_board_move_path(@deal), params: { outcome: "won" }, as: :turbo_stream
    assert_select "turbo-stream[action='replace']", 4
    assert_select "turbo-stream template .is-collapsed", 0
    assert_select "turbo-stream template a.board-column__add", 1
  end
end
