require "application_system_test_case"

class DealsTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "create a deal, move it through the stages to won, and lose another" do
    click_link "Deals"
    click_link "Add a deal"
    fill_in "Name", with: "Harbor annual order"
    pick_option "Maya Patel", from: "Contact"
    fill_in "Value", with: "4200"
    click_button "Create Deal"

    assert_selector "h1", text: "Harbor annual order"
    assert_text "$4,200.00"
    assert_selector ".stage-bar .meta", text: "Stage 1 of 4 · Lead"

    click_button "Advance to Qualified"
    assert_selector ".stage-bar .meta", text: "Stage 2 of 4 · Qualified"
    # Choosing a stage moves the deal at once; there is no Move button with JavaScript on.
    assert_no_button "Move"
    select "Negotiation", from: "Move to stage"
    assert_selector ".stage-bar .meta", text: "Stage 4 of 4 · Negotiation"
    assert_equal "Negotiation", Deal.find_by!(name: "Harbor annual order").stage.name
    assert_no_button "Advance to"
    assert_selector ".activity", text: "Moved from Qualified to Negotiation"

    click_button "Mark as won"
    assert_selector ".stage-bar--won .chip--won", text: "Won"
    assert_selector ".activity", text: "Marked as won"

    click_link "Deals"
    click_link "Won"
    assert_link "Harbor annual order"

    click_link "Open"
    click_link "Northstar renewal"
    find("summary", text: "Mark as lost").click
    fill_in "Reason", with: "Went with a competitor"
    click_button "Mark as lost"
    assert_selector ".stage-bar--lost .chip--lost", text: "Lost"
    assert_text "Went with a competitor"

    click_button "Reopen"
    assert_button "Advance to Proposal"
  end

  test "move a deal on the board by drag and by the card menu without a page reload" do
    visit deal_board_path
    page.execute_script("window.boardMarker = 'still here'")
    assert_selector "#column_stage_12 .board-column__count", text: "1 deal"

    drag_card("#card_deal_301", "#column_stage_13")
    assert_selector "#column_stage_13 #card_deal_301"
    # The stage it left is empty now, so it folds to a slim rail; its toggle opens it.
    assert_selector "#column_stage_12.is-collapsed"
    find("#column_stage_12 .board-column__toggle").click
    assert_selector "#column_stage_12:not(.is-collapsed) .board-column__count", text: "0 deals"
    assert_selector "#column_stage_13 .board-column__total", text: "$4,200.00"
    assert_equal stages(:proposal), deals(:renewal).reload.stage

    within "#card_deal_301" do
      find("button[aria-label='Move Northstar renewal']").click
      select "Negotiation", from: "Move to"
      click_button "Move"
    end
    assert_selector "#column_stage_14 #card_deal_301"
    assert_selector "#column_stage_13.is-collapsed .board-column__count", text: "0 deals", visible: :all
    assert_equal "still here", page.evaluate_script("window.boardMarker")

    # A click anywhere on a card opens its deal; the card menu does not.
    find("#card_deal_301 .deal__amount").click
    assert_selector "h1", text: "Northstar renewal"
  end

  test "the board shows one stage at a time on a phone" do
    page.driver.browser.manage.window.resize_to(400, 800)
    visit deal_board_path
    assert_selector "#column_stage_12 #card_deal_301", visible: true
    assert_no_selector "#column_stage_11", visible: true
    select "Lead (0)", from: "Stage"
    assert_selector "#column_stage_11", visible: true
    assert_no_selector "#column_stage_12", visible: true
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  private
    # Selenium's native drag is unreliable in headless Chrome, so dispatch the
    # same HTML5 drag events a browser fires; the board controller handles them.
    def drag_card(card, column)
      page.execute_script(<<~JS, find(card), find(column))
        const [card, column] = arguments
        const data = new DataTransfer()
        const fire = (el, type) => el.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: data }))
        fire(card, "dragstart")
        fire(column, "dragenter")
        fire(column, "dragover")
        fire(column, "drop")
        fire(card, "dragend")
      JS
    end

  # A pack can add many saved views; they live in one Views menu, and the open
  # one shows as a tab, so the tab row never sprawls.
  test "a list with many saved views never makes the page scroll sideways" do
    16.times do |n|
      SavedView.create!(shared: true, record_type: "Deal", key: "wide_view_#{n}", name: "A long view name number #{n}", position: 50 + n)
    end
    overflow = "document.documentElement.scrollWidth - document.documentElement.clientWidth"

    [ [ 360, 800 ], [ 1400, 900 ] ].each do |width, height|
      page.driver.browser.manage.window.resize_to(width, height)
      visit deals_path
      assert_no_selector ".view-tabs a", text: "A long view name number 15"
      assert_equal 0, page.evaluate_script(overflow), "#{width}px wide"

      open_saved_view "A long view name number 15"
      assert_selector ".view-tabs a.view-tabs__saved[aria-current='page']", text: "A long view name number 15"
      assert_equal 0, page.evaluate_script(overflow), "#{width}px wide, with a view open"
    end
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end
end
