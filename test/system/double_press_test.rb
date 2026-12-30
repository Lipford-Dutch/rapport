require "application_system_test_case"

# The second press of a double click or double tap acts only on what the first
# one acted on (app/javascript/double_press.js).
class DoublePressTest < ApplicationSystemTestCase
  # Where, and what is pressed there.
  PLACES = {
    "Done on Today" => [ "/today?owner=team", ".tasks li:nth-child(2) .task__check" ],
    "Tomorrow on Today" => [ "/today?owner=team", ".tasks li:nth-child(2) [aria-label$='to tomorrow']" ],
    "Next week on Today" => [ "/today?owner=team", ".tasks li:nth-child(2) [aria-label$='to next week']" ],
    "Done on Tasks" => [ "/tasks?owner=team", ".tasks li:nth-child(2) .task__check" ],
    "Tomorrow on Tasks" => [ "/tasks?owner=team", ".tasks li:nth-child(2) [aria-label$='to tomorrow']" ],
    "Done on a record" => [ "/deals/301", ".tasks .task__check" ],
    "a deal in Deals" => [ "/deals", "tr[data-row-link-url='/deals/301']" ],
    "a deal in the attention list" => [ "/attention/deals?owner=team", "tr[data-row-link-url]" ],
    "a deal on the board" => [ "/deals/board", ".deal[data-row-link-url='/deals/301']" ],
    "a stage's Move down" => [ "/pipelines", "[aria-label='Move Lead down']" ],
    "Archive on a deal" => [ "/deals/301", "form[action$='/archive'] button" ],
    "Restore on a deal" => [ "/deals/304", "form[action$='/restore'] button" ],
    "Advance on a deal" => [ "/deals/301", "form[action$='/advance'] button" ],
    "Preview merge" => [ "/contacts/201/merge", "#main form[method=get] .actions button" ],
    "a button that asks first" => [ "/saved_views/1/edit", "#main form[data-turbo-confirm] button" ]
  }.freeze
  WIDTHS = { "wide" => [ 1400, 900 ], "390" => [ 390, 844 ] }.freeze

  setup { sign_in users(:owner) }

  teardown do
    touch_screen false
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  WIDTHS.each_key do |width|
    %i[ mouse touch ].each do |kind|
      PLACES.each do |name, (path, selector)|
        test "a double press acts once: #{name}, #{width}, #{kind}" do
          open_at width, kind, path
          assert_acts_once selector, kind
        end
      end
    end
  end

  %i[ mouse touch ].each do |kind|
    test "a double press acts once: Open navigation, 390, #{kind}" do
      open_at "390", kind, "/contacts"
      assert_acts_once "[aria-label='Open navigation']", kind
      assert_selector ".sidebar.is-open"
      assert_current_path "/contacts"
    end
  end

  test "Undo opens again what a double press on Done completed" do
    open_at "wide", :mouse, "/today?owner=team"
    open_tasks = Task.open.ids
    assert_acts_once ".tasks li:nth-child(2) .task__check", :mouse
    done = Task.find((open_tasks - Task.open.ids).sole)
    assert_selector ".today-status", text: "Task completed: #{done.title}"

    a_moment_later
    click_button "Undo"
    assert_selector ".today-status", text: "Task reopened: #{done.title}"
    assert_equal open_tasks.sort, Task.open.ids.sort
  end

  test "a double press on an answer in the board's lost dialog presses nothing behind it" do
    visit_loaded deal_board_path
    drag_card ".deal[data-deal-id='301']", "[data-outcome='lost']"
    assert_selector "dialog.board-dialog[open]"
    assert_acts_once "dialog.board-dialog button[type=button]", :mouse
    assert_current_path deal_board_path
  end

  { mouse: 10, touch: 30 }.each do |kind, near|
    test "what appears where the last press was takes no press until later: #{kind}" do
      put "<button type='button'>One</button>"
      press_in_time { press [ 60, 60 ], kind; put("<button type='button'>Two</button>"); press [ 60, 60 ], kind }
      assert_equal 1, pressed
      a_moment_later
      press [ 60, 60 ], kind
      assert_equal 2, pressed
    end

    test "a control that appears after a press on nothing takes no press either: #{kind}" do
      put "<p>Words</p>"
      press_in_time { press [ 60, 60 ], kind; put("<button type='button'>One</button>"); press [ 60, 60 ], kind }
      assert_equal 0, pressed
    end

    test "a button pressed twice is pressed twice: #{kind}" do
      put "<button type='button'>One</button>"
      press_in_time { 2.times { press [ 60, 60 ], kind } }
      assert_equal 2, pressed
    end

    test "a button that now does something else is not pressed again: #{kind}" do
      put "<form action='/one'><button type='button'>One</button></form>"
      press_in_time do
        press [ 60, 60 ], kind
        page.execute_script("window.thing.setAttribute('action', '/two')")
        press [ 60, 60 ], kind
      end
      assert_equal 1, pressed
    end

    test "a press beside a button and then on it is a press: #{kind}" do
      put "<button type='button'>One</button>"
      press_in_time { press [ 60, 98 + near / 2 ], kind; press [ 60, 98 ], kind }
      assert_equal 1, pressed
    end

    test "two buttons pressed one after the other are both pressed: #{kind}" do
      put "<div><button type='button'>One</button><button type='button'>Two</button></div>"
      press_in_time { press [ 40, 60 ], kind; press [ 80, 60 ], kind }
      assert_equal 2, pressed
    end
  end

  test "a double click selects a word, and a drag after a click selects text" do
    put "<textarea>Wordsworth</textarea>"
    press_in_time do
      page.driver.browser.action(duration: 0).move_to_location(40, 30).double_click.perform
      assert_equal "Wordsworth", selected

      page.driver.browser.action(duration: 0).move_to_location(40, 30).click
        .click_and_hold.move_to_location(70, 30).release.perform
      assert_not_empty selected
    end
  end

  private
    def open_at(width, kind, path)
      page.driver.browser.manage.window.resize_to(*WIDTHS.fetch(width))
      touch_screen(kind == :touch)
      visit_loaded path
    end

    # Presses it, waits until something else lies there, and presses the same
    # spot again in time for a double click: that second press reaches nothing.
    def assert_acts_once(selector, kind)
      assert_selector selector, visible: :all
      spot = page.evaluate_script(<<~JS, selector)
        (() => {
          const control = window.firstPressed = document.querySelector(arguments[0])
          const menu = control.closest("details")
          if (menu) menu.open = true
          control.scrollIntoView({ block: "center", inline: "center", behavior: "instant" })
          const box = control.getBoundingClientRect()
          return [Math.round(box.x + box.width / 2), Math.round(box.y + box.height / 2)]
        })()
      JS
      assert page.evaluate_script("window.firstPressed.contains(document.elementFromPoint(...arguments[0]))", spot), "#{selector} is covered"

      press_in_time do
        press spot, kind
        page.document.synchronize do
          changed = page.evaluate_script(<<~JS, spot)
            !document.documentElement.ariaBusy && !document.querySelector("form[aria-busy]") &&
              !window.firstPressed.contains(document.elementFromPoint(...arguments[0]))
          JS
          raise Capybara::ExpectationNotMet, "the same still lies there" unless changed
        end
        page.execute_script(<<~JS)
          window.reached = []
          document.addEventListener("click", (event) => window.reached.push(event.target.outerHTML.slice(0, 120)), true)
        JS
        press spot, kind
      end
      assert_empty page.evaluate_script("window.reached")
    end

    # However slow the computer is, the presses in the block come a quarter of a
    # second after one another by the page's own clock.
    def press_in_time
      a_moment_later
      page.execute_script(<<~JS)
        let at = performance.now() + window.eventsAhead
        window.addEventListener("pointerdown", () => { at += 250 }, true)
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() { return at } })
      JS
      yield
    end

    def press((x, y), kind)
      if kind == :touch
        touch_screen true
        touch "touchStart", [ { x: x, y: y } ]
        touch "touchEnd", []
      else
        page.driver.browser.action(duration: 0).move_to_location(x, y).click.perform
      end
    end

    def touch(type, points) = page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: type, touchPoints: points)
    def touch_screen(on) = page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: on)

    # Covers the page with a blank sheet that has one thing on it, from 20 to 100
    # pixels each way, and counts the clicks that reach a button there.
    def put(html)
      page.execute_script(<<~JS, html)
        window.thing?.parentElement.remove()
        window.pressed ||= 0
        const holder = document.createElement("div")
        holder.style.cssText = "position: fixed; z-index: 9999; inset: 0; background: white"
        holder.innerHTML = arguments[0]
        window.thing = holder.firstElementChild
        window.thing.style.cssText = "position: absolute; display: flex; left: 20px; top: 20px; width: 80px; height: 80px; margin: 0"
        for (const button of window.thing.querySelectorAll("button")) button.style.cssText = "flex: 1; min-width: 0"
        window.thing.addEventListener("click", (event) => { if (event.target.closest("button")) window.pressed += 1 })
        document.body.append(holder)
      JS
    end

    def pressed = page.evaluate_script("window.pressed")
    def selected = page.evaluate_script("window.thing.value.slice(window.thing.selectionStart, window.thing.selectionEnd)")
end
