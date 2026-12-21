require "test_helper"

class DealBoardControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
    @deal = deals(:renewal)
  end

  test "show lists open stages of the current pipeline with counts and totals" do
    get deal_board_path
    assert_response :success
    assert_select ".board-column", 4
    assert_select "#column_stage_12 .board-column__count", "1 deal"
    assert_select "#column_stage_12 .board-column__total", "$4,200.00"
    assert_select "#column_stage_12 #card_deal_301"
    assert_select "#card_deal_302", 0, "won deals stay off the board"
    assert_select "#card_deal_304", 0, "archived deals stay off the board"
    assert_select "#column_stage_11 .board-column__empty", "No deals in this stage."
  end

  test "an empty stage is a collapsed rail; cards open their deal and flag a missing next task" do
    get deal_board_path
    assert_select "#column_stage_11.board-column--empty.is-collapsed button.board-column__toggle[aria-expanded='false']"
    assert_select "#column_stage_12.is-collapsed", 0
    assert_select ".board-wrap[data-controller~='row-link']"
    assert_select "#card_deal_301[data-row-link-url='#{deal_path(@deal)}']"
    assert_select "#card_deal_301 .deal__owner .avatar--xs"
    assert_select "#card_deal_301 .deal__no-task", 0, "the renewal has an open task"

    tasks(:call_jordan).update!(completed_at: Time.current)
    get deal_board_path
    assert_select "#card_deal_301 .deal__no-task", text: /No next task/
  end

  test "a hidden stage shows on the board only while it holds open deals" do
    stages(:proposal).update!(hidden: true)
    get deal_board_path
    assert_select ".board-column", 3
    assert_select "#column_stage_13", 0
    assert_select "#board-stage option", 3
    assert_select "#card_deal_301 select[name='stage_id'] option", text: "Proposal", count: 0

    @deal.update!(stage: stages(:proposal))
    get deal_board_path
    assert_select ".board-column", 4
    assert_select "#column_stage_13 #card_deal_301"

    patch deal_board_move_path(@deal), params: { stage_id: stages(:negotiation).id }, as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action='remove'][target='column_stage_13']"
    assert_select "turbo-stream[action='replace'][target='column_stage_14'] template #card_deal_301"
    assert stages(:proposal).reload.persisted?
  end

  test "a move answers with Turbo Streams for both columns" do
    patch deal_board_move_path(@deal), params: { stage_id: stages(:negotiation).id }, as: :turbo_stream
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='replace'][target='column_stage_12']" do
      assert_select "template .board-column__count", "0 deals"
    end
    assert_select "turbo-stream[action='replace'][target='column_stage_14']" do
      assert_select "template #card_deal_301"
      assert_select "template .board-column__total", "$4,200.00"
    end
    assert_equal stages(:negotiation), @deal.reload.stage
  end

  test "the same move without JavaScript redirects back to the board" do
    patch deal_board_move_path(@deal), params: { stage_id: stages(:lead).id }
    assert_redirected_to deal_board_path
    assert_equal stages(:lead), @deal.reload.stage
  end

  test "a move to another pipeline's stage is refused" do
    patch deal_board_move_path(@deal), params: { stage_id: stages(:long_1).id }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[target='board_status'] template", text: /must belong to the Sales pipeline/
    assert_equal stages(:qualified), @deal.reload.stage
  end

  test "a closed deal cannot be moved from the board" do
    patch deal_board_move_path(deals(:spring_order)), params: { stage_id: stages(:lead).id }, as: :turbo_stream
    assert_response :not_found
  end
end

class DealBoardPipelinesTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "with two pipelines the board heading shows a pipeline select, keeps the choice in the URL, and shows that pipeline's stages" do
    get deal_board_path
    assert_select ".pipeline-tabs", count: 0
    assert_select ".page-heading form.pipeline-picker[action='#{deal_board_path}'] select#pipeline-picker option[value='long']", text: "Long pipeline"
    assert_select "select#pipeline-picker option[selected]", text: "Sales pipeline"
    assert_select ".board-column", count: 4

    get deal_board_path(pipeline: "long")
    assert_select ".board-column", count: 12
    assert_select ".page-heading a[href='#{new_deal_path(pipeline: 'long')}']"

    get deal_board_path(pipeline: "nope")
    assert_select ".board-column", count: 4
  end

  test "with one active pipeline there is no select, and the heading names the pipeline" do
    get deal_board_path
    assert_select ".page-heading__sub", count: 0

    deals(:long_deal).win!(by: users(:owner))
    pipelines(:long).archive!
    get deal_board_path
    assert_select ".pipeline-switch", count: 0
    assert_select ".page-heading__sub", text: "Sales pipeline"
  end

  test "a move from another pipeline's board returns to that board" do
    patch deal_board_move_path(deals(:long_deal)), params: { stage_id: stages(:long_2).id }
    assert_redirected_to deal_board_path(pipeline: "long")
  end
end
