require "application_system_test_case"

# The question asked before something is changed (app/javascript/confirm.js).
class ConfirmTest < ApplicationSystemTestCase
  QUESTION = "Archive 1 company? They can be restored from the Archived list."

  ENTER = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, text: "\r" }
  SPACE = { key: " ", code: "Space", windowsVirtualKeyCode: 32, text: " " }

  # At the same spot double_press.js would ignore the second press too. Beside it
  # only the guard after an answer does.
  BESIDE = { "behind it" => 0, "beside it" => 60 }.freeze

  setup do
    sign_in users(:owner)
    visit_loaded companies_path
    find("input[aria-label='Select Harbor Books']").check
    select "Archive", from: "Action"
  end

  # The next test gets the same browser, and a touch screen makes rows taller.
  teardown { page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false) }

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

  test "a tap delivered after the timer goes by when the finger went down" do
    ask
    put_a_button_behind "Cancel"
    stop_the_clock
    press_on find_button("Cancel"), :touch
    let_pass 500
    let_pass(-10) # The tap was waiting for the page when the timer ran.
    pointer_action(:touch).move_by(60, 0).click.perform
    assert_equal 0, page.evaluate_script("window.pressed"), gap_seen
  end

  { mouse: 100, touch: 200, pen: 300 }.each do |kind, gap|
    BESIDE.each do |where, away|
      test "the second press of a double click on Cancel presses nothing #{where}: #{kind}" do
        ask
        put_a_button_behind "Cancel"
        seen = press_twice("Cancel", kind, gap, away)
        assert_refused
        assert_equal 0, page.evaluate_script("window.pressed"), seen
        assert_equal "Apply", focused.text
      end

      test "the page takes no press until 500 ms after the last ignored one, #{where}: #{kind}" do
        ask
        put_a_button_behind "Cancel"
        seen = press_twice("Cancel", kind, 499, away)
        assert_equal 0, page.evaluate_script("window.pressed"), seen
        # Each at the other spot, where only the guard after an answer ignores it.
        there = away.zero? ? 60 : -60
        { 499 => [ there, 0 ], 500 => [ -there, 1 ] }.each do |gap, (way, times)|
          let_pass gap
          pointer_action(kind).move_by(way, 0).click.perform
          assert_equal times, page.evaluate_script("window.pressed"), gap_seen
        end
      end
    end
  end

  BESIDE.each do |where, away|
    test "the presses just after OK press nothing #{where} on the next page" do
      ask
      mouse = page.driver.browser.action(duration: 0)
      mouse.move_to(find_button("OK", disabled: false).native)
      answer_and_keep_pressing(-> { mouse.click.move_by(away, 0).perform }) { mouse.click.perform }
    end
  end

  test "Enter still held down after OK presses nothing on the next page" do
    ask
    assert_button "OK", disabled: false
    focused.send_keys :tab
    answer_and_keep_pressing(-> { key_down ENTER }) { key_down ENTER, repeat: true }
    key_up ENTER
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

    a_moment_later
    press ENTER # Pressed anew.
    assert_selector "dialog.confirm-dialog"
  end

  { "Enter" => :ENTER, "Space" => :SPACE }.each do |name, key|
    test "#{name} pressed twice on Cancel does not ask again" do
      ask
      stop_the_clock
      2.times { press self.class.const_get(key); let_pass 100 }
      assert_refused
      assert_equal "Apply", focused.text
    end
  end

  test "words typed in a text field just after an answer keep their spaces" do
    ask
    put_behind "Cancel", "<textarea></textarea>"
    hold_the_half_second
    click_button "Cancel"
    page.execute_script("window.behind.focus()")
    "a b c d e f".each_char do |letter|
      press letter == " " ? SPACE : { key: letter, text: letter }
    end
    assert_equal "a b c d e f", page.evaluate_script("window.behind.value")
  end

  test "a click into a text field just after an answer places the cursor there" do
    ask
    put_behind "Cancel", "<input type='text'>"
    seen = press_twice("Cancel", :mouse, 150)
    press({ key: "c", text: "c" }) # Opens a form anywhere else.
    assert_equal "c", page.evaluate_script("window.behind.value"), seen
  end

  test "Enter in a text field just after an answer does not send its form" do
    ask
    put_behind "Cancel", "<form><input type='text'></form>"
    page.execute_script(<<~JS)
      window.sent = 0
      window.behind.addEventListener("submit", (event) => { event.preventDefault(); window.sent += 1 })
    JS
    hold_the_half_second
    click_button "Cancel"
    page.execute_script("window.behind.querySelector('input').focus()")
    press ENTER
    assert_equal 0, page.evaluate_script("window.sent")
    end_the_half_second
    press ENTER
    assert_equal 1, page.evaluate_script("window.sent")
  end

  %i[ mouse touch pen ].each do |kind|
    test "a press that begins just after an answer is ignored as a whole: #{kind}" do
      ask
      put_a_button_behind "Cancel"
      hold_the_half_second
      answer_and_press_again "Cancel", kind
      assert_equal 0, page.evaluate_script("window.pressed")
      a_moment_later
      click_button "Behind"
      assert_equal 1, page.evaluate_script("window.pressed")
    end

    test "a press in a text field just after an answer arrives as a whole: #{kind}" do
      ask
      put_behind "Cancel", "<input type='text'>"
      hold_the_half_second
      answer_and_press_again "Cancel", kind
      assert_equal %w[ pointerdown mousedown pointerup mouseup click ].sort, arrived.sort
    end
  end

  test "Space just after an answer is ignored or typed as a whole" do
    ask
    put_behind "Cancel", "<div><button type='button'>Behind</button><input type='text'></div>"
    hold_the_half_second
    click_button "Cancel"

    page.execute_script("window.behind.querySelector('button').focus()")
    key_down SPACE
    end_the_half_second
    key_down SPACE, repeat: true
    key_up SPACE
    assert_empty arrived

    say_no(QUESTION) { click_button "Apply" }
    forget_arrived
    hold_the_half_second
    page.execute_script("document.documentElement.classList.add('just-answered'); window.behind.querySelector('input').focus()")
    key_down SPACE
    end_the_half_second
    key_up SPACE
    assert_equal %w[ keydown input keyup ], arrived
    assert_equal " ", page.evaluate_script("window.behind.querySelector('input').value")
  end

  # Every way a question can close while a finger rests on it.
  CLOSINGS = {
    "Cancel" => ->(test) { test.click_button "Cancel" },
    "OK" => ->(test) { test.click_button "OK" },
    "Escape" => ->(test) { test.send(:focused).send_keys :escape },
    "Enter" => ->(test) { test.send(:press, ENTER) },
    "Space" => ->(test) { test.send(:press, SPACE) },
    "a page visit" => ->(test) { test.page.execute_script("window.Turbo.visit('/contacts')") },
    "a refresh" => ->(test) { test.page.execute_script("window.Turbo.session.refresh(location.href)") },
    "a stream that replaces it" => ->(test) {
      test.page.execute_script(<<~JS)
        document.querySelector("dialog.confirm-dialog").id = "replaced"
        window.Turbo.renderStreamMessage('<turbo-stream action="replace" target="replaced"><template></template></turbo-stream>')
      JS
    }
  }.freeze

  CLOSINGS.each do |name, close|
    %w[ soon late ].each do |lifted|
      test "a finger resting on a question presses nothing behind it when it closes: #{name}, lifted #{lifted}" do
        ask
        assert_button "OK", disabled: false
        put_behind find(".confirm-dialog__question"), "<button type='button'>Behind</button>"
        page.execute_script("document.addEventListener('turbo:render', () => document.body.append(window.behind.parentElement || window.behind))")
        hold_the_half_second
        finger_down
        instance_exec(self, &close)
        assert_no_selector "dialog.confirm-dialog", visible: :all
        assert_current_path contacts_path if name == "a page visit"
        assert_selector "button", text: "Behind"
        end_the_half_second if lifted == "late" && page.evaluate_script("!!window.endTheHalfSecond")
        finger_up
        assert_not_includes arrived, "click"
        assert_not_includes arrived, "mousedown"

        end_the_half_second if lifted == "soon" && page.evaluate_script("!!window.endTheHalfSecond")
        forget_arrived
        a_moment_later
        finger_down
        finger_up
        assert_includes arrived, "click" # A new press is one again.
      end
    end
  end

  test "a finger resting on a question answers nothing in the next one" do
    ask
    finger_down middle_of(find_button("OK"))
    focused.send_keys :escape
    assert_no_selector "dialog.confirm-dialog", visible: :all
    press ENTER # On the button that asked.
    assert_button "OK", disabled: false
    finger_up
    assert_selector "dialog.confirm-dialog"
    assert_not archived?
    a_moment_later
    finger_down middle_of(find_button("OK"))
    finger_up
    assert_text "1 company archived."
  end

  test "a mouse button held on a question presses nothing behind it when it closes" do
    ask
    put_behind find(".confirm-dialog__question"), "<button type='button'>Behind</button>"
    spot = middle_of(page.evaluate_script("window.behind"))
    mouse_down spot
    focused.send_keys :escape
    assert_no_selector "dialog.confirm-dialog", visible: :all
    mouse_up spot
    assert_not_includes arrived, "click"
    a_moment_later
    mouse_down spot
    mouse_up spot
    assert_includes arrived, "click"
  end

  { "a finger, asked by a key" => [ :finger, :key ], "a finger, asked by the mouse" => [ :finger, :mouse ],
    "a mouse button, asked by a key" => [ :mouse, :key ] }.each do |name, (held, asked_by)|
    %w[ OK Cancel ].product(%w[ soon late ]).each do |answer, lifted|
      test "a press that began before the question does not answer it: #{name}, on #{answer}, lifted #{lifted}" do
        ask
        spot = middle_of(find_button(answer, disabled: :all))
        focused.send_keys :escape
        assert_no_selector "dialog.confirm-dialog", visible: :all

        held == :finger ? finger_down(spot) : mouse_down(spot)
        page.execute_script("arguments[0].focus()", find_button("Apply")) # The mouse took the focus.
        asked_by == :key ? press(ENTER) : click_button("Apply")
        assert_selector "dialog.confirm-dialog"
        assert_button "OK", disabled: false if lifted == "late"
        held == :finger ? finger_up : mouse_up(spot)
        assert_selector "dialog.confirm-dialog"
        assert_not archived?

        assert_button "OK", disabled: false if answer == "OK"
        a_moment_later
        held == :finger ? finger_down(spot) : mouse_down(spot)
        held == :finger ? finger_up : mouse_up(spot)
        answer == "OK" ? assert_text("1 company archived.") : assert_refused
      end
    end
  end

  # What a press just after an answer may reach: fields it only puts a cursor in.
  TEXT_FIELDS = [
    "<textarea></textarea>", "<input>", *%w[ text email tel url ].map { |type| "<input type='#{type}'>" }
  ].freeze
  GUARDED = [
    *%w[ button submit reset checkbox radio number range date time datetime-local month week color file search password image ]
      .map { |type| "<input type='#{type}'>" },
    "<button type='button'>x</button>", "<a href='#x'>x</a>", "<select><option>x</option></select>",
    "<select multiple><option>x</option></select>", "<details><summary>x</summary>y</details>",
    "<label>x<input type='checkbox'></label>", "<div contenteditable>x</div>", "<div role='button' tabindex='0'>x</div>",
    "<div role='textbox' tabindex='0'>x</div>", "<div draggable='true' tabindex='0'>x</div>", "<div tabindex='0'>x</div>",
    "<input role='combobox'>", "<input list='x'>", "<input readonly>", "<input disabled>", "<textarea readonly></textarea>",
    "<input data-action='click->x#y'>", "<input data-action='focus->x#y'>", "<a href='#x'><input></a>",
    "<div role='button'><input></div>", "<audio controls></audio>"
  ].freeze

  test "just after an answer only a text field takes a click or Space" do
    ask
    spot = find_button("Cancel").native.rect
    put_behind "Cancel", "<i></i>"
    hold_the_half_second
    click_button "Cancel"

    (TEXT_FIELDS + GUARDED).each do |control|
      page.execute_script("window.putBehind(arguments[0])", control)
      page.driver.browser.action(duration: 0)
        .move_to_location((spot.x + spot.width / 2).to_i, (spot.y + spot.height / 2).to_i).click.perform
      clicked = arrived
      forget_arrived
      page.execute_script("(window.behind.querySelector('input') || window.behind).focus()")
      press SPACE
      typed = arrived
      forget_arrived

      if TEXT_FIELDS.include?(control)
        assert_includes clicked, "click", control
        assert_includes typed, "keydown", control
        assert_equal " ", page.evaluate_script("window.behind.type === 'email' || window.behind.type === 'url' ? ' ' : window.behind.value"), control
      else
        assert_empty clicked, control
        assert_empty typed, control
      end
    end
  end

  private
    # The half second lasts until it is ended, however slow the computer is.
    def hold_the_half_second
      page.execute_script(<<~JS)
        const real = window.realTimeout ||= window.setTimeout
        window.setTimeout = (run, wait, ...rest) => {
          if (wait !== 500 || !String(run).includes("just-answered")) return real(run, wait, ...rest) // Turbo has one too.
          window.endTheHalfSecond = run
        }
      JS
    end

    def end_the_half_second
      page.execute_script("window.setTimeout = window.realTimeout; window.endTheHalfSecond()")
      assert_no_selector "html.just-answered"
    end

    # The half second ends while the second press is down. In one go, since a
    # finger that is still down is lost between two.
    def answer_and_press_again(answer, kind)
      page.execute_script(<<~JS)
        const { get } = Object.getOwnPropertyDescriptor(Event.prototype, "timeStamp")
        const downs = new Set()
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() {
          if (this.type === "pointerdown" && !downs.has(this) && downs.add(this).size === 2) window.realTimeout(() => window.endTheHalfSecond())
          return get.call(this)
        } })
      JS
      pointer = Selenium::WebDriver::Interactions.pointer(kind, name: kind.to_s)
      page.driver.browser.action(devices: [ pointer ], duration: 0).move_to(find_button(answer).native).click
        .pause(device: pointer, duration: 0.8).pointer_down(:left)
        .pause(device: pointer, duration: 0.4).pointer_up(:left).perform
      assert_no_selector "html.just-answered"
    end

    def middle_of(element)
      box = element.native.rect
      { x: box.x + box.width / 2, y: box.y + box.height / 2 }
    end

    # On what put_behind covers, or at a spot.
    def finger_down(spot = middle_of(page.evaluate_script("window.behind")))
      page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true)
      page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ spot ])
    end

    def finger_up = page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])

    def mouse_down(spot) = mouse_event("mousePressed", spot, buttons: 1)
    def mouse_up(spot) = mouse_event("mouseReleased", spot, buttons: 0)
    def mouse_event(type, spot, buttons:)
      page.driver.browser.execute_cdp("Input.dispatchMouseEvent", type:, button: "left", buttons:, clickCount: 1, **spot)
    end

    # Puts a control in the page at the very spot of an answer or the question,
    # and notes every press that reaches it.
    def put_behind(covered, html)
      covered = find_button(covered) if covered.is_a?(String)
      page.execute_script(<<~JS, covered, html)
        const box = arguments[0].getBoundingClientRect()
        window.putBehind = (html) => {
          window.behind?.remove()
          const arrived = window.arrived = []
          const holder = document.createElement("div")
          holder.innerHTML = html
          window.behind = holder.firstElementChild
          window.behind.style.cssText = `position: fixed; z-index: 999; left: ${box.left}px; top: ${box.top}px; width: ${box.width}px; height: ${box.height}px`
          for (const type of ["pointerdown", "mousedown", "pointerup", "mouseup", "click", "keydown", "keyup", "input", "change", "toggle"]) {
            window.behind.addEventListener(type, () => arrived.push(type))
          }
          document.body.append(window.behind)
        }
        window.putBehind(arguments[1])
      JS
    end

    def arrived = page.evaluate_script("window.arrived")
    def forget_arrived = page.execute_script("window.arrived.length = 0")

    def ask
      click_button "Apply"
      assert_selector ".confirm-dialog__question", text: QUESTION
    end

    # A button in the page at the very spot of the answer and 60 pixels on, counting its presses.
    def put_a_button_behind(answer)
      page.execute_script(<<~JS, find_button(answer))
        const box = arguments[0].getBoundingClientRect()
        const button = document.createElement("button")
        button.textContent = "Behind"
        button.type = "button"
        button.style.cssText = `position: fixed; z-index: 999; left: ${box.left}px; top: ${box.top}px; width: ${box.width + 60}px; height: ${box.height}px`
        window.pressed = 0
        button.addEventListener("click", () => { window.pressed += 1 })
        document.body.append(window.behind = button)
      JS
    end

    # Stops the clock the app goes by: the time of its events and its half
    # second. It moves on only by let_pass, however slow the computer is.
    def stop_the_clock
      page.execute_script(<<~JS)
        const { get } = Object.getOwnPropertyDescriptor(Event.prototype, "timeStamp")
        const { setTimeout: set, clearTimeout: clear } = window
        const timers = []
        let now = performance.now() + (window.eventsAhead || 0)
        window.letPass = (ms) => {
          now += ms
          timers.filter(({ due }) => due <= now).forEach((timer) => { timer.due = Infinity; timer.run() })
        }
        // The app reads the time of every press as it begins and as it ends.
        window.presses = [] // { event, at, really, up }
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() {
          const really = get.call(this)
          const last = window.presses.at(-1)
          if (["pointerdown", "keydown"].includes(this.type) && last?.event !== this) window.presses.push({ event: this, at: now, really })
          if (["pointerup", "keyup"].includes(this.type) && last) last.up ??= really
          return now
        } })
        window.setTimeout = (run, wait, ...rest) => {
          if (!String(run).includes("just-answered")) return set(run, wait, ...rest)
          return -timers.push({ run, due: now + wait })
        }
        window.clearTimeout = (id) => { id < 0 ? timers[-id - 1].due = Infinity : clear(id) }
      JS
    end

    def let_pass(ms) = page.execute_script("window.letPass(arguments[0])", ms)

    # Gives what gap_seen says, for a test that fails.
    def press_twice(answer, kind, gap, away = 0)
      stop_the_clock
      press_on find_button(answer), kind
      let_pass gap
      pointer_action(kind).move_by(away, 0).click.perform
      gap_seen
    end

    def press_on(element, kind) = pointer_action(kind).move_to(element.native).click.perform

    def pointer_action(kind)
      pointer = Selenium::WebDriver::Interactions.pointer(kind, name: kind.to_s)
      page.driver.browser.action(devices: [ pointer ], duration: 0)
    end

    def gap_seen
      before, last = page.evaluate_script("window.presses.slice(-2).map(({ at, really, up }) => ({ at, really, up }))")
      format("The page saw this press %d ms after the one before it (really %.0f ms after that was let go)",
        last["at"] - before["at"], last["really"] - before["up"])
    end

    # Holds the request back 250 ms, and puts a focused button on the page that
    # follows at the spot of OK. The first press is on OK, and the block presses
    # again, 100 ms later each time, until well after that page is there.
    def answer_and_keep_pressing(first)
      assert_button "OK", disabled: false
      stop_the_clock
      page.execute_script(<<~JS, find_button("OK"))
        const box = arguments[0].getBoundingClientRect()
        Object.assign(window, { pressed: 0, sent: 0, nextPageAt: Infinity })
        document.addEventListener("turbo:before-fetch-request", (event) => {
          if (event.detail.fetchOptions.method.toUpperCase() === "GET") return
          window.sent += 1
          event.preventDefault()
          setTimeout(() => event.detail.resume(), 250)
        })
        document.addEventListener("turbo:render", () => {
          const button = document.createElement("button")
          button.type = "button"
          button.style.cssText = `position: fixed; z-index: 999; left: ${box.left}px; top: ${box.top}px; width: ${box.width + 60}px; height: ${box.height}px`
          button.addEventListener("click", () => { window.pressed += 1 })
          document.body.append(button)
          button.focus()
          window.nextPageAt = window.presses.length
        })
      JS
      first.call
      page.document.synchronize do
        let_pass 100
        yield
        raise Capybara::ExpectationNotMet, "the next page is not there" unless page.evaluate_script("window.presses.length - window.nextPageAt >= 8")
      end
      assert_text "1 company archived."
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
