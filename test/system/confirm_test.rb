require "application_system_test_case"

# The question asked before something is changed (app/javascript/confirm.js).
class ConfirmTest < ApplicationSystemTestCase
  QUESTION = "Archive 1 company? They can be restored from the Archived list."

  ENTER = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, text: "\r" }
  SPACE = { key: " ", code: "Space", windowsVirtualKeyCode: 32, text: " " }

  setup do
    sign_in users(:owner)
    visit_loaded companies_path
    find("input[aria-label='Select Harbor Books']").check
    select "Archive", from: "Action"
  end

  test "it is a dialog named by its question, with the focus on Cancel" do
    ask
    dialog = find("dialog.confirm-dialog")
    assert_equal "dialog", dialog.native.aria_role
    assert_equal QUESTION, dialog.native.accessible_name
    assert_equal "Cancel", focused.text

    assert_button "OK", disabled: false
    focused.send_keys :tab
    assert_equal "OK", focused.text
  end

  test "Enter on the open question means no, and the focus goes back to the button" do
    ask
    focused.send_keys :enter
    assert_refused
    assert_equal "Apply", focused.text
  end

  test "Escape means no, and the focus goes back to the button" do
    ask
    focused.send_keys :escape
    assert_refused
    assert_equal "Apply", focused.text
    ask # Nothing of the first is in the way.
  end

  test "a click outside means no, a click on the question nothing" do
    ask
    find(".confirm-dialog__question").click
    assert_selector "dialog.confirm-dialog"

    page.driver.browser.action.move_to_location(5, 5).click.perform
    assert_refused
  end

  test "page shortcuts do nothing while it is open" do
    ask
    find(".confirm-dialog__question").click
    focused.send_keys "/" # Opens the search anywhere else.
    assert_no_selector "dialog[open]:not(.confirm-dialog)"
    assert_selector "dialog.confirm-dialog"
  end

  test "a double click on the button asks and answers nothing" do
    find_button("Apply").double_click
    assert_selector "dialog.confirm-dialog"
    assert_button "OK", disabled: false
    assert_not archived?
  end

  test "OK cannot be pressed at first, when a double click may land on it" do
    asked = page.evaluate_script(<<~JS)
      (() => {
        window.answered = import("confirm").then(({ ask }) => {
          const answer = ask("Sure?", document.querySelector(".bulk-bar [type=submit]"))
          window.disabledAtFirst = document.querySelector("[data-answer=yes]").disabled
          return answer
        })
        return true
      })()
    JS
    assert asked
    assert_selector "dialog.confirm-dialog"
    assert page.evaluate_script("window.disabledAtFirst")
    click_button "OK"
    assert page.evaluate_async_script("window.answered.then(arguments[0])")
    assert_equal "Apply", focused.text # Safari does not focus a button on a click.
  end

  test "a second question while one is open gets no, and leaves the first open" do
    ask
    second = page.evaluate_async_script(<<~JS)
      import("confirm").then(({ ask }) => ask("Another?", document.body)).then(arguments[0])
    JS
    assert_equal false, second
    assert_selector ".confirm-dialog__question", text: QUESTION, count: 1
    click_button "OK"
    assert_text "1 company archived."
  end

  test "a page that is replaced while it is open means no" do
    page.execute_script(<<~JS)
      import("confirm").then(({ ask }) => { window.answered = ask("Sure?", document.querySelector(".bulk-bar [type=submit]")) })
    JS
    assert_selector "dialog.confirm-dialog"
    page.execute_script("window.Turbo.visit('/contacts')")
    assert_current_path contacts_path
    assert_equal false, page.evaluate_async_script("window.answered.then(arguments[0])")
    assert_refused

    go_back
    assert_current_path companies_path
    assert_refused
  end

  test "yes is not taken for a button that has left the page" do
    ask
    page.execute_script("document.querySelector('.bulk-bar').remove()")
    click_button "OK"
    assert_refused
  end

  test "it can ask again after a no" do
    say_no(QUESTION) { click_button "Apply" }
    say_yes(QUESTION) { click_button "Apply" }
    assert_text "1 company archived."
  end

  { mouse: 100, touch: 200, pen: 300 }.each do |kind, gap|
    test "the second press of a double click on Cancel presses nothing behind it: #{kind}" do
      ask
      put_a_button_behind "Cancel"
      press_twice "Cancel", kind, gap
      assert_refused
      assert_equal 0, page.evaluate_script("window.pressed")
    end
  end

  test "the second press of a double click on OK presses nothing on the next page" do
    ask
    answer_and_keep_pressing do
      pointer = Selenium::WebDriver::Interactions.pointer(:mouse, name: "mouse")
      action = page.driver.browser.action(devices: [ pointer ], duration: 0).move_to(find_button("OK").native).click
      25.times { action.pause(device: pointer, duration: 0.1).click }
      action.perform
    end
  end

  test "Enter still held down after OK presses nothing on the next page" do
    ask
    assert_button "OK", disabled: false
    focused.send_keys :tab
    answer_and_keep_pressing do
      key_down ENTER
      25.times { sleep 0.1; key_down ENTER, repeat: true }
      page.execute_script("if (window.nextPage) window.onNextPage += 1")
      key_down ENTER, repeat: true
      key_up ENTER
    end
  end

  test "the page can be pressed again soon after an answer" do
    ask
    put_a_button_behind "Cancel"
    click_button "Cancel"
    assert_no_selector "html.just-answered"
    click_button "Behind"
    assert_equal 1, page.evaluate_script("window.pressed")
  end

  test "Enter held down on Cancel does not ask again" do
    ask
    key_down ENTER
    2.times { key_down ENTER, repeat: true }
    assert_refused
    assert_no_selector "html.just-answered"
    key_down ENTER, repeat: true
    key_up ENTER
    assert_refused

    press ENTER # Pressed anew.
    assert_selector "dialog.confirm-dialog"
  end

  { "Enter" => :ENTER, "Space" => :SPACE }.each do |name, key|
    test "#{name} pressed twice on Cancel does not ask again" do
      ask
      2.times { press self.class.const_get(key) }
      assert_refused
      assert_equal "Apply", focused.text
    end
  end

  private
    def ask
      click_button "Apply"
      assert_selector ".confirm-dialog__question", text: QUESTION
    end

    # A button in the page at the very spot of the answer, counting its presses.
    def put_a_button_behind(answer)
      page.execute_script(<<~JS, find_button(answer))
        const box = arguments[0].getBoundingClientRect()
        const button = document.createElement("button")
        button.textContent = "Behind"
        button.type = "button"
        button.style.cssText = `position: fixed; z-index: 999; left: ${box.left}px; top: ${box.top}px; width: ${box.width}px; height: ${box.height}px`
        window.pressed = 0
        button.addEventListener("click", () => { window.pressed += 1 })
        document.body.append(button)
      JS
    end

    def press_twice(answer, kind, gap)
      pointer = Selenium::WebDriver::Interactions.pointer(kind, name: kind.to_s)
      page.driver.browser.action(devices: [ pointer ], duration: 0).move_to(find_button(answer).native)
        .click.pause(device: pointer, duration: gap / 1000.0).click.perform
    end

    # Holds the request back 250 ms, and puts a focused button on the page that
    # follows at the spot of OK. The block presses OK and goes on pressing.
    def answer_and_keep_pressing
      assert_button "OK", disabled: false
      page.execute_script(<<~JS, find_button("OK"))
        const box = arguments[0].getBoundingClientRect()
        Object.assign(window, { pressed: 0, sent: 0, onNextPage: 0, nextPage: false })
        document.addEventListener("turbo:before-fetch-request", (event) => {
          if (event.detail.fetchOptions.method.toUpperCase() === "GET") return
          window.sent += 1
          event.preventDefault()
          setTimeout(() => event.detail.resume(), 250)
        })
        document.addEventListener("turbo:render", () => {
          const button = document.createElement("button")
          button.type = "button"
          button.style.cssText = `position: fixed; z-index: 999; left: ${box.left}px; top: ${box.top}px; width: ${box.width}px; height: ${box.height}px`
          button.addEventListener("click", () => { window.pressed += 1 })
          document.body.append(button)
          button.focus()
          window.nextPage = true
        })
        window.addEventListener("pointerdown", () => { if (window.nextPage) window.onNextPage += 1 }, true)
      JS
      yield
      assert_text "1 company archived."
      assert_operator page.evaluate_script("window.onNextPage"), :>, 0, "nothing was pressed after the page changed"
      assert_equal 0, page.evaluate_script("window.pressed")
      assert_equal 1, page.evaluate_script("window.sent")
    end

    def key_down(key, repeat: false) = key_event("keyDown", **key, autoRepeat: repeat)
    def key_up(key) = key_event("keyUp", **key.except(:text))

    def press(key)
      key_down key
      key_up key
    end

    def key_event(type, **key) = page.driver.browser.execute_cdp("Input.dispatchKeyEvent", type:, **key)

    def focused = page.driver.browser.switch_to.active_element

    def assert_refused
      assert_no_selector "dialog.confirm-dialog", visible: :all
      assert_not archived?
    end

    def archived? = companies(:harbor).reload.archived?
end
