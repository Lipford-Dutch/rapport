require "test_helper"

class DealProgressControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    @deal = deals(:renewal)
  end

  test "move to a stage in the pipeline" do
    patch move_deal_path(@deal), params: { stage_id: stages(:negotiation).id }
    assert_redirected_to deal_path(@deal)
    assert_equal stages(:negotiation), @deal.reload.stage
    assert_equal users(:member), @deal.activities.first.user
  end

  test "an invalid stage move is refused and changes nothing" do
    patch move_deal_path(@deal), params: { stage_id: stages(:long_5).id }
    assert_redirected_to deal_path(@deal)
    assert_match "must belong to the Sales pipeline", flash[:alert]
    assert_equal stages(:qualified), @deal.reload.stage

    patch move_deal_path(@deal), params: { stage_id: 0 }
    assert_equal "Choose a stage.", flash[:alert]

    patch move_deal_path(deals(:spring_order)), params: { stage_id: stages(:lead).id }
    assert_match "reopen it first", flash[:alert]
    assert_equal stages(:proposal), deals(:spring_order).reload.stage
  end

  test "advance moves to the next stage and fails on the last" do
    patch advance_deal_path(@deal)
    assert_equal "Moved to Proposal.", flash[:notice]
    assert_equal stages(:proposal), @deal.reload.stage

    @deal.update!(stage: stages(:negotiation))
    patch advance_deal_path(@deal)
    assert_match "already the last stage", flash[:alert]
  end

  test "win and reopen" do
    patch win_deal_path(@deal)
    assert_redirected_to deal_path(@deal)
    assert @deal.reload.won?

    patch reopen_deal_path(@deal)
    assert @deal.reload.open?
  end

  test "losing without a reason is refused" do
    patch lose_deal_path(@deal), params: { lost_reason: "  " }
    assert_redirected_to deal_path(@deal)
    assert_match "Lost reason can't be blank", flash[:alert]
    assert @deal.reload.open?

    patch lose_deal_path(@deal)
    assert @deal.reload.open?

    patch lose_deal_path(@deal), params: { lost_reason: "Went quiet" }
    assert @deal.reload.lost?
    assert_equal "Went quiet", @deal.lost_reason
  end
end
