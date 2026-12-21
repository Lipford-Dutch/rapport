require "application_system_test_case"

# The board scrolls inside itself, never the page, and a card's footer never
# draws one thing over another (#116 review).
class BoardLayoutTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "with ten or more stages only the board scrolls sideways, also while a card is dragged" do
    stages = Stage.where(pipeline: pipelines(:long)).order(:position).to_a
    assert_operator stages.size, :>=, 10
    stages.each_with_index { |stage, i| Deal.create!(name: "Deal #{i}", contact: contacts(:maya), owner: users(:owner), stage: stage, value: 10) }

    [ 1400, 1280 ].each do |width|
      page.driver.browser.manage.window.resize_to(width, 900)
      visit deal_board_path(pipeline: "long")
      assert_selector ".board-column", count: stages.size
      assert_page_fits
      assert_operator page.evaluate_script("document.querySelector('.board').scrollWidth"), :>, width

      card = find(".deal", match: :first)
      page.execute_script(<<~JS, card)
        arguments[0].dispatchEvent(new DragEvent("dragstart", { bubbles: true, cancelable: true, dataTransfer: new DataTransfer() }))
      JS
      assert_selector ".board-outcome--lost", visible: true
      assert_page_fits
      page.execute_script("arguments[0].dispatchEvent(new DragEvent('dragend', { bubbles: true }))", card)
    end
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  test "a card with an idle badge and no next task keeps its owner's avatar whole" do
    stages(:qualified).update!(rotting_days: 5)
    deal = Deal.create!(name: "Rather long deal name for a busy card", contact: contacts(:maya), owner: users(:member), stage: stages(:qualified), value: 1000)
    deal.update_columns(last_activity_at: 8.days.ago, created_at: 20.days.ago)
    visit deal_board_path

    within "#card_deal_#{deal.id}" do
      assert_selector ".chip--rot", text: "Idle"
      assert_selector ".deal__no-task", text: "No next task"
    end
    boxes = page.evaluate_script(<<~JS)
      (() => {
        const card = document.getElementById("card_deal_#{deal.id}")
        const box = (sel) => { const r = card.querySelector(sel).getBoundingClientRect(); return [ r.left, r.top, r.right, r.bottom ] }
        return { avatar: box(".deal__owner .avatar"), rot: box(".chip--rot"), task: box(".deal__no-task"), menu: box(".deal__menu"), card: box(".deal__foot") }
      })()
    JS
    avatar = boxes["avatar"]
    assert_in_delta avatar[3] - avatar[1], avatar[2] - avatar[0], 1, "the avatar keeps its round shape"
    %w[rot task menu].each do |other|
      assert_not overlap?(avatar, boxes[other]), "the avatar and #{other} overlap: #{boxes.inspect}"
    end
    assert_not overlap?(boxes["rot"], boxes["task"]), "the two badges overlap"
    assert_not overlap?(boxes["task"], boxes["menu"]), "the badge and the menu overlap"
  end

  private
    def assert_page_fits
      widths = page.evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
      assert_equal widths[1], widths[0], "the page scrolls sideways"
    end

    def overlap?(a, b)
      a[0] < b[2] - 0.5 && b[0] < a[2] - 0.5 && a[1] < b[3] - 0.5 && b[1] < a[3] - 0.5
    end
end
