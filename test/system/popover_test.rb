require "application_system_test_case"

# A menu opens in the window's corner and is then moved beside its button. On a
# busy page that can take a moment, in which it must not take a press.
class PopoverTest < ApplicationSystemTestCase
  # What a page that is busy just then does: the menu is open and not moved yet.
  HOLD = <<~JS
    window.frames = []
    window.realFrame = window.requestAnimationFrame
    window.requestAnimationFrame = (callback) => window.frames.push(callback)
    window.holdToggle = (event) => event.stopImmediatePropagation()
    window.addEventListener("toggle", window.holdToggle, true)
  JS
  RELEASE = <<~JS
    window.removeEventListener("toggle", window.holdToggle, true)
    window.requestAnimationFrame = window.realFrame
    window.frames.forEach((callback) => callback(performance.now()))
  JS

  setup { sign_in users(:owner) }

  test "a card's menu takes no press and no focus before it is in place" do
    visit_loaded deal_board_path
    assert_waits_until_in_place "Move Northstar renewal", "#move_deal_301"
    assert_predicate deals(:renewal).reload, :open?

    click_button "Mark as won"
    assert_selector "#board_status", text: "Marked Northstar renewal as won.", visible: :all
  end

  test "Reset password takes no press and no focus before it is in place" do
    visit_loaded users_path
    assert_waits_until_in_place "Reset password for Sam Chen", "#reset_password_user_2"
    fill_in "New password", with: "typed after it was in place"
  end

  test "a menu opened before the page's scripts were ready is put in place by them" do
    visit_loaded deal_board_path
    page.execute_script(<<~JS)
      const menu = document.querySelector("#move_deal_301")
      menu.removeAttribute("data-controller")
      setTimeout(() => menu.showPopover(), 50)
      setTimeout(() => menu.setAttribute("data-controller", "popover"), 250)
    JS
    assert_selector "#move_deal_301[data-placed]"
  end

  test "a press on the sidebar just after opening a menu goes to the sidebar" do
    { deal_board_path => "Move Northstar renewal", users_path => "Reset password for Sam Chen" }.each do |path, button|
      visit_loaded path
      page.execute_script(HOLD)
      find("button[aria-label='#{button}']").click
      click_link "Today"
      page.execute_script(RELEASE) # Turbo draws the next page in a frame too.
      assert_selector "h1", text: "Today"
    end
    assert_predicate deals(:renewal).reload, :open?
  end

  # Chrome passes this without the height in buttons.css; the Mac app does not,
  # so scripts/desktop-window.py asks the same in the app's own window.
  test "a menu is as tall as what is in it and leaves its button in sight" do
    visit_loaded deal_board_path
    assert_beside_its_button "Move Northstar renewal", "#move_deal_301"
    visit_loaded users_path
    assert_beside_its_button "Reset password for Sam Chen", "#reset_password_user_2"
  end

  private
    def assert_beside_its_button(button, menu)
      find("button[aria-label='#{button}']").click
      assert_selector "#{menu}[data-placed]"
      height, content, covers = page.evaluate_script(<<~JS)
        (() => {
          const menu = document.querySelector("#{menu}")
          const box = menu.getBoundingClientRect()
          const button = document.querySelector("[popovertarget='" + menu.id + "']").getBoundingClientRect()
          menu.style.height = 0
          const content = menu.scrollHeight + menu.offsetHeight - menu.clientHeight
          menu.style.height = ""
          return [box.height, content, box.left < button.right && button.left < box.right && box.top < button.bottom && button.top < box.bottom]
        })()
      JS
      assert_in_delta content, height, 1, "the menu is as tall as what is in it"
      assert_not covers, "the menu covers its button"
    end

    def assert_waits_until_in_place(button, menu)
      page.execute_script(HOLD)
      find("button[aria-label='#{button}']").click
      assert page.evaluate_script("document.querySelector('#{menu}').matches(':popover-open')"), "the menu is open"

      reached, tabbed = page.evaluate_script(<<~JS)
        (() => {
          const menu = document.querySelector("#{menu}")
          const box = menu.getBoundingClientRect()
          const steps = [...Array(20).keys()].map((n) => (n + 0.5) / 20)
          const reached = steps.flatMap((x) => steps.map((y) => document.elementFromPoint(box.x + x * box.width, box.y + y * box.height)))
            .filter((under) => menu.contains(under)).map((under) => under.outerHTML.slice(0, 80))
          const fields = [...menu.querySelectorAll("button, input:not([type=hidden]), select")]
          return [reached, fields.filter((field) => { field.focus(); return document.activeElement === field }).map((field) => field.outerHTML.slice(0, 80))]
        })()
      JS
      assert_empty reached, "a press reaches the menu"
      assert_empty tabbed, "the focus lands in the menu"
      find("button[aria-label='#{button}']").send_keys :tab
      assert_not page.evaluate_script("document.querySelector('#{menu}').contains(document.activeElement)"), "Tab goes into the menu"

      page.execute_script(RELEASE)
      assert_selector "#{menu}[data-placed]"
      find("button[aria-label='#{button}']").send_keys :tab
      assert page.evaluate_script("document.querySelector('#{menu}').contains(document.activeElement)"), "Tab goes into the menu once it is in place"
    end
end
