require "application_system_test_case"

# The board's owner filter, Won and Lost drop zones, focus after a move and the
# empty board (#116).
class BoardOutcomesTest < ApplicationSystemTestCase
  setup do
    @sams = Deal.create!(name: "Sam's deal", contact: contacts(:maya), owner: users(:member), stage: stages(:qualified), value: 1000)
    sign_in users(:owner)
  end

  test "the owner filter narrows the board and stays in the URL" do
    visit deal_board_path
    assert_selector "#column_stage_12 .board-column__count", text: "2 deals"
    select "Mine", from: "Owner"
    assert_selector "#column_stage_12 .board-column__count", text: "1 deal"
    assert_no_selector "#card_deal_#{@sams.id}"
    assert_current_path deal_board_path(owner: "me")

    select "Sam Chen", from: "Owner"
    assert_selector "#card_deal_#{@sams.id}"
    assert_no_selector "#card_deal_301"
    assert_selector "#column_stage_12 .board-column__total", text: "$1,000.00"
  end

  test "dropping on Won marks the deal won; dropping on Lost asks for the reason first" do
    visit deal_board_path
    assert_selector ".board-outcomes", visible: :hidden
    drag_card("#card_deal_301", ".board-outcome--won")
    assert_no_selector "#card_deal_301"
    assert_selector "#board_status", text: "Marked Northstar renewal as won.", visible: :all
    assert_predicate deals(:renewal).reload, :won?
    assert_selector ".board-outcomes", visible: :hidden

    drag_card("#card_deal_#{@sams.id}", ".board-outcome--lost")
    within "dialog.board-dialog" do
      assert_text "Why was Sam's deal lost?"
      assert_equal "board-lost-reason", page.evaluate_script("document.activeElement.id")
      fill_in "Reason", with: "Went quiet"
      click_button "Mark as lost"
    end
    assert_no_selector "dialog.board-dialog[open]"
    assert_no_selector "#card_deal_#{@sams.id}"
    assert_equal "Went quiet", @sams.reload.lost_reason

    # The board is empty now, so every column shows open with a way to add a deal.
    assert_no_selector ".board-column.is-collapsed"
    assert_selector ".board-column__empty", text: "No deals yet.", count: 4
    assert_link "Add a deal", class: "board-column__add"
  end

  test "the card menu marks a deal won or lost, and a move focuses the card and announces it" do
    visit deal_board_path
    within "#card_deal_301" do
      open_card_menu "Northstar renewal"
      select "Proposal", from: "Move to"
      click_button "Move"
    end
    assert_selector "#column_stage_13 #card_deal_301"
    assert_selector "#board_status", text: "Moved Northstar renewal to Proposal.", visible: :all
    assert_selector "#card_deal_301 .deal__name:focus", text: "Northstar renewal"

    within "#card_deal_#{@sams.id}" do
      open_card_menu "Sam's deal"
      fill_in "Lost reason", with: "Timing"
      click_button "Mark as lost"
    end
    assert page.has_css?("#board_status", text: "Marked Sam's deal as lost.", visible: :all),
      "the board did not say the deal is lost; the page is #{page.current_path}"
    assert_no_selector "#card_deal_#{@sams.id}"
    assert_equal "Timing", @sams.reload.lost_reason
    assert_selector "#column_stage_12 h2:focus", text: "Qualified"

    within "#card_deal_301" do
      open_card_menu "Northstar renewal"
      click_button "Mark as won"
    end
    assert_no_selector "#card_deal_301"
    assert_predicate deals(:renewal).reload, :won?
  end

  test "the phone stage picker counts follow a move" do
    page.driver.browser.manage.window.resize_to(400, 800)
    visit deal_board_path
    assert_selector "#board-stage option", text: "Qualified (2)"
    within "#card_deal_301" do
      open_card_menu "Northstar renewal"
      select "Proposal", from: "Move to"
      click_button "Move"
    end
    assert_selector "#board-stage option", text: "Qualified (1)"
    assert_selector "#board-stage option", text: "Proposal (1)"
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end
end
