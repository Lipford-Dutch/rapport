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
  SIZES = WIDTHS.merge("tall" => [ 1400, 5000 ]).freeze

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

  # They only change what is shown, so pressing them quickly may go on.
  { "the details of a record" => [ "390", "/contacts/201", ".detail-rail__toggle", "aria-expanded" ],
    "a menu" => [ "wide", "/contacts/201", "summary[aria-label='More actions']", "open" ]
  }.each do |name, (width, path, selector, state)|
    %i[ mouse touch ].each do |kind|
      test "three quick presses open, close and open again: #{name}, #{kind}" do
        open_at width, kind, path
        shown = -> { page.evaluate_script(<<~JS, selector, state) }
          (() => { const button = document.querySelector(arguments[0]); return (button.closest("details") || button).getAttribute(arguments[1]) })()
        JS
        before = shown.call
        press_it = pressing(selector, kind)
        press_in_time do
          3.times do |n|
            press_it.call
            assert_equal n.odd?, shown.call == before, "after press #{n + 1}"
          end
        end
      end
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

  # Pages that are loaded in full after a press.
  LOADS = {
    "a merge" => ->(test) {
      test.visit_loaded "/contacts/202/merge?into=201"
      test.check "confirm"
      ".form-section--danger button"
    },
    "an erasure" => ->(test) {
      test.visit_loaded "/contacts/202/erase"
      test.fill_in "confirmation", with: test.find_field("confirmation")[:placeholder]
      test.assert_selector ".button--danger-solid:not([disabled])"
      ".button--danger-solid"
    },
    "an import" => ->(test) {
      test.visit_loaded "/import/new?record_type=Contact"
      test.attach_file "CSV file", test.file_fixture("contacts.csv")
      test.click_button "Upload and map columns"
      test.click_button "Check rows"
      test.assert_selector "#import-run-form button"
      "#import-run-form button"
    }
  }.freeze

  WIDTHS.each_key do |width|
    %i[ mouse touch ].each do |kind|
      LOADS.each do |name, prepare|
        test "a double press acts once over a full page load: #{name}, #{width}, #{kind}" do
          open_at width, kind, "/account"
          selector = prepare.call(self)
          a_moment_later
          stop_the_clock_after_a_load do
            spot = page.evaluate_script(<<~JS, selector)
              (() => {
                const button = document.querySelector(arguments[0])
                button.scrollIntoView({ block: "center", behavior: "instant" })
                const box = button.getBoundingClientRect()
                return [Math.round(box.x + 30), Math.round(box.y + box.height / 2)]
              })()
            JS
            expecting_new_page { press spot, kind }
            page.execute_script(<<~JS)
              window.reached = []
              document.addEventListener("click", (event) => window.reached.push(event.target.outerHTML.slice(0, 120)), true)
            JS
            press spot, kind
            page.execute_script("window.endTheFirstWait()") # The ignored press has started another.
            press spot, kind
            assert_empty page.evaluate_script("window.reached")

            page.execute_script("window.endTheHalfSecond()")
            a_moment_later
            press spot, kind
            assert_not_empty page.evaluate_script("window.reached")
          end
        end
      end
    end
  end

  test "an early tap delivered after the timer waits even before the scripts load" do
    visit_loaded "/account"
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [ "*/assets/*.js" ])
    page.execute_script("sessionStorage.setItem('rapport:pressed', Date.now())")
    stop_the_clock_after_a_load do
      page.visit "/account"
      assert page.evaluate_script("window.earlyPresses && !window.earlyPresses.signal.aborted")
      put "<button type=button>One</button>"
      page.execute_script(<<~JS)
        window.endTheHalfSecond()
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() { return 100 } })
      JS
      press [ 60, 60 ], :touch
      assert_equal 0, pressed
    end
  ensure
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
    page.driver.browser.execute_cdp("Network.disable")
  end

  test "the scripts take over both halves of a key press from the early guard" do
    visit_loaded "/account"
    page.execute_script("sessionStorage.setItem('rapport:pressed', Date.now())")
    stop_the_clock_after_a_load do
      page.visit "/account"
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "no scripts yet" unless page.evaluate_script("!!window.Turbo?.config.forms.confirm")
      end
      put "<button type=button>One</button>"
      page.execute_script(<<~JS)
        window.thing.focus()
        window.released = 0
        window.thing.addEventListener("keyup", () => window.released++)
      JS
      key "keyDown"
      page.execute_script("window.endTheHalfSecond()")
      key "keyUp"
      assert_equal 0, page.evaluate_script("window.released")
      a_moment_later
      key "keyDown"
      key "keyUp"
      assert_equal 1, page.evaluate_script("window.released")
    end
  end

  test "early keys wait for the page before the scripts load" do
    visit_loaded "/account"
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [ "*/assets/*.js" ])
    page.execute_script("sessionStorage.setItem('rapport:pressed', Date.now())")
    stop_the_clock_after_a_load do
      page.visit "/account"
      put "<button type=button>One</button>"
      page.execute_script("window.thing.focus()")
      %w[ Enter Space ].each do |code|
        key "keyDown", code: code
        key "keyUp", code: code
        assert_equal 0, pressed
      end
      page.execute_script("window.endTheFirstWait()")
      assert_selector "html.just-answered"
      put "<textarea></textarea>"
      page.execute_script("window.thing.focus()")
      key "keyDown", code: "Space"
      key "keyUp", code: "Space"
      assert_equal " ", page.evaluate_script("window.thing.value")
    end
  ensure
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
    page.driver.browser.execute_cdp("Network.disable")
  end

  test "a third press is ignored too on a page whose scripts have not run yet" do
    open_at "wide", :mouse, "/account"
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [ "*/assets/*.js" ])
    page.execute_script("sessionStorage.setItem('rapport:pressed', Date.now())")
    stop_the_clock_after_a_load do
      page.visit "/account"
      press [ 700, 300 ], :mouse
      page.execute_script("window.endTheFirstWait()")
      assert_selector "html.just-answered"
      page.execute_script("window.endTheHalfSecond()")
      assert_no_selector "html.just-answered"
    end
  ensure
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
    page.driver.browser.execute_cdp("Network.disable")
  end

  test "an ignored Enter or Space starts the half second again on a page loaded in full" do
    open_at "wide", :mouse, "/account"
    %w[ Enter Space ].each do |code|
      page.execute_script("sessionStorage.setItem('rapport:pressed', Date.now())")
      stop_the_clock_after_a_load do
        page.visit "/account"
        page.document.synchronize do # confirm.js has run.
          raise Capybara::ExpectationNotMet, "no scripts yet" unless page.evaluate_script("!!window.Turbo?.config.forms.confirm")
        end
        put "<button type='button'>One</button>"
        page.execute_script("window.thing.focus()")
        2.times do
          key "keyDown", code: code
          key "keyUp", code: code
          page.execute_script("window.endTheFirstWait()")
        end
        assert_selector "html.just-answered"
        assert_equal 0, pressed

        page.execute_script("window.endTheHalfSecond()")
        a_moment_later
        key "keyDown", code: code
        key "keyUp", code: code
        assert_equal 1, pressed
      end
    end
  end

  test "a page loaded in full takes no press for exactly half a second after the last one" do
    visit_loaded "/account"
    now = 1_800_000_000_000
    in_new_pages(<<~JS) do
      Date.now = () => #{now}
      const add = DOMTokenList.prototype.add
      window.added = []
      DOMTokenList.prototype.add = function(...names) { window.added.push(...names); return add.apply(this, names) }
    JS
      { 499 => true, 500 => false, 86_400_000 => false, -1 => false }.each do |ago, blocked|
        page.execute_script("sessionStorage.setItem('rapport:pressed', arguments[0])", now - ago)
        page.visit "/account"
        assert_equal blocked, page.evaluate_script("window.added.includes('just-answered')"), "#{ago} ms after the press"
        assert_nil page.evaluate_script("sessionStorage.getItem('rapport:pressed')")
      end
    end
  end

  test "the time of the last press is right in a page that was open while the computer slept" do
    in_new_pages(<<~JS) do
      // An hour's sleep: the page's clock did not move on, the computer's did.
      const now = Date.now
      Date.now = () => now() + 3600000
      window.mark = Number(sessionStorage.getItem("rapport:pressed"))
      window.addEventListener("pointerdown", () => sessionStorage.setItem("test:pressed", Date.now()), true)
    JS
      visit_loaded "/account"
      put "<button type='button'>One</button>"
      a_moment_later
      press [ 60, 60 ], :mouse
      page.visit "/account"
      wrong_by = page.evaluate_script("window.mark - Number(sessionStorage.getItem('test:pressed'))")
      assert_operator wrong_by.abs, :<, 60_000
    end
  end

  # What puts the focus on something new.
  KEYS = {
    "Edit on a contact" => [ "/contacts/201", "a.button[href$='/edit']" ],
    "Edit a contact's email" => [ "/contacts/201", "[aria-label='Edit Email']" ],
    "Edit a deal's owner" => [ "/deals/301", "[aria-label='Edit Owner']" ],
    "Edit on a task" => [ "/tasks", ".task__edit" ]
  }.freeze

  KEYS.each do |name, (path, selector)|
    %i[ twice held ].each do |how|
      test "Enter pressed #{how} acts once: #{name}" do
        visit_loaded path
        record_sent
        page.execute_script("window.firstPressed = document.querySelector(arguments[0]); window.firstPressed.focus()", selector)
        press_in_time do
          key "keyDown"
          key "keyUp" if how == :twice
          assert_selector ":is(input, select):focus"
          page.execute_script("window.sent = []") # Opening the form is what the first press is for.
          3.times { key "keyDown", autoRepeat: how == :held }
          key "keyUp"
          a_moment_later
        end
        assert_selector ":is(input, select):focus"
        assert_empty page.evaluate_script("window.sent")
      end
    end
  end

  test "Enter pressed twice on Open navigation goes nowhere" do
    open_at "390", :mouse, "/contacts"
    record_sent
    page.execute_script("document.querySelector(\"[aria-label='Open navigation']\").focus()")
    press_in_time { 2.times { key "keyDown"; key "keyUp" } }
    assert_selector ".sidebar.is-open"
    assert_empty page.evaluate_script("window.sent")
  end

  test "Enter pressed twice on Move in a card's menu acts once" do
    visit_loaded deal_board_path
    open_card_menu "Northstar renewal"
    within("#move_deal_301") { select "Proposal", from: "Move to" }
    record_sent
    page.execute_script("document.querySelector('#move_deal_301 [type=submit]').focus()")
    press_in_time do
      key "keyDown"
      key "keyUp"
      assert_selector "#column_stage_13 #card_deal_301"
      assert page.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0](true)))")
      3.times { key "keyDown"; key "keyUp" }
    end
    assert_equal 1, page.evaluate_script("window.sent.length")
  end

  # Enter picks the record, and the next Enter there would send the form.
  { "Jordan Ellis" => :twice, "Maya Patel" => :held, "Nothing in particular" => :twice }.each do |record, how|
    test "Enter pressed #{how} on #{record} in a record picker does not send the form" do
      visit_loaded "/tasks/new"
      fill_in "task[title]", with: "Call back"
      record_sent
      find_field("About").click
      assert_selector ".combobox__option", text: record
      at = all(".combobox__option").index { |option| option.text.include?(record) }
      until page.evaluate_script("document.querySelectorAll('.combobox__option')[#{at}].matches('.combobox__option--active')")
        page.driver.browser.action.send_keys(:arrow_down).perform
      end
      press_in_time do
        key "keyDown"
        key "keyUp" if how == :twice
        assert_no_selector ".combobox__option"
        2.times { key "keyDown", autoRepeat: how == :held }
        key "keyUp"
        a_moment_later
      end
      assert_empty page.evaluate_script("window.sent")
      key "keyDown"
      key "keyUp"
      assert_text "Task added"
    end
  end

  %i[ twice held ].each do |how|
    test "Enter pressed #{how} in the record picker of a contact's form does not save it" do
      visit_loaded "/contacts/201/edit"
      record_sent
      picker = find_field("Company")
      picker.click
      picker.set("Harbor")
      assert_selector ".combobox__option", text: "Harbor"
      until page.evaluate_script("document.querySelector('.combobox__option').matches('.combobox__option--active')")
        page.driver.browser.action.send_keys(:arrow_down).perform
      end
      press_in_time do
        key "keyDown"
        key "keyUp" if how == :twice
        assert_no_selector ".combobox__option"
        2.times { key "keyDown", autoRepeat: how == :held }
        key "keyUp"
        a_moment_later
      end
      assert_empty page.evaluate_script("window.sent")
      assert_current_path "/contacts/201/edit"
      key "keyDown"
      key "keyUp"
      assert_current_path "/contacts/201"
      assert_equal companies(:harbor), contacts(:jordan).reload.company
    end
  end

  test "a double click selects a word in a record picker" do
    visit_loaded "/tasks/new"
    find_field("About").set("Wordsworth")
    a_moment_later
    page.driver.browser.action(duration: 0).move_to(find_field("About").native).double_click.perform
    assert_equal "Wordsworth", page.evaluate_script("document.activeElement.value.slice(document.activeElement.selectionStart, document.activeElement.selectionEnd)")
  end

  # The answer is there, but the page is not drawn yet: the same button still
  # lies there and can be pressed.
  { "Advance" => [ "/deals/301", "form[action$='/advance'] button", -> { deals(:renewal).reload.stage.name }, "Proposal" ],
    "Move down" => [ "/pipelines", "[aria-label='Move Lead down']", -> { stages(:lead).reload.position - stages(:qualified).reload.position }, 1 ]
  }.each do |name, (path, selector, outcome, once)|
    %i[ mouse touch ].each do |kind|
      test "a double press sends once while the page is still being drawn: #{name}, #{kind}" do
        open_at "wide", kind, path
        hold_the_drawing
        press_it = pressing(selector, kind)
        press_in_time do
          press_it.call
          assert_answered 1
          2.times { press_it.call }
          assert_equal 1, page.evaluate_script("window.sent.length")
          a_moment_later
          draw
        end
        assert_equal once, instance_exec(&outcome)
      end
    end
  end

  test "Enter pressed twice in a text field sends its form once while the page is still being drawn" do
    visit_loaded "/deals/301"
    hold_the_drawing
    fill_in "Task", with: "Call back"
    press_in_time do
      key "keyDown"
      key "keyUp"
      assert_answered 1
      key "keyDown"
      5.times { key "keyDown", autoRepeat: true }
      key "keyUp"
      assert_equal 1, page.evaluate_script("window.sent.length")
      draw
    end
    assert_text "Task added"
    assert_equal 1, Task.where(title: "Call back").count
  end

  test "half a second later the same button sends again" do
    open_at "wide", :mouse, "/deals/301"
    hold_the_drawing
    press_it = pressing("form[action$='/advance'] button", :mouse)
    press_in_time { press_it.call }
    assert_answered 1
    a_moment_later
    press_it.call
    assert_answered 2
  end

  # A form sent long ago no longer holds back a button that sends nothing now.
  { "a click" => ->(test) { test.send(:pressing, "form[action$='/advance'] button", :mouse) },
    "Enter in a text field" => ->(test) {
      test.fill_in "Task", with: "Call back"
      -> { test.send(:key, "keyDown"); test.send(:key, "keyUp") }
    }
  }.each do |name, prepare|
    test "what was sent is forgotten at the next press that counts: #{name}" do
      open_at "wide", :mouse, "/deals/301"
      hold_the_drawing
      press_it = prepare.call(self)
      press_in_time { press_it.call }
      assert_answered 1
      page.execute_script(<<~JS)
        window.asked = 0
        window.addEventListener("submit", (event) => { window.asked += 1; event.preventDefault(); event.stopImmediatePropagation() }, true)
      JS
      a_moment_later
      2.times { press_it.call }
      assert_equal 2, page.evaluate_script("window.asked")
    end
  end

  test "a form refused late does not let another one be sent twice" do
    open_at "wide", :mouse, "/deals/301"
    hold_the_drawing
    press_it = pressing("form[action$='/advance'] button", :mouse)
    press_in_time do
      press_it.call
      assert_answered 1
      page.execute_script(<<~JS)
        const formElement = document.querySelector(".task-form")
        formElement.dispatchEvent(new CustomEvent("turbo:submit-end", { bubbles: true, detail: { formSubmission: { formElement }, success: false } }))
      JS
      press_it.call
      a_moment_later
      draw
    end
    assert_text "Advance to Negotiation"
    assert_equal 1, page.evaluate_script("window.sent.length")
    assert_equal "Proposal", deals(:renewal).reload.stage.name
  end

  %i[ mouse touch ].each do |kind|
    test "what could not be sent can be sent again at once: offline, #{kind}" do
      open_at "wide", kind, "/deals/301"
      hold_the_drawing
      press_it = pressing("form[action$='/advance'] button", kind)
      press_in_time do
        offline { press_it.call; assert_answered 1 }
        press_it.call
        assert_answered 2
        draw
      end
      assert_text "Advance to Negotiation"
      assert_equal "Proposal", deals(:renewal).reload.stage.name
    end

    test "what could not be sent can be sent again at once: refused, #{kind}" do
      open_at "wide", kind, "/deals/301"
      hold_the_drawing
      page.execute_script("document.querySelector('.task-form').noValidate = true") # An empty title gets a 422.
      press_it = pressing(".task-form [type=submit]", kind)
      press_in_time do
        2.times { |n| press_it.call; assert_answered n + 1 }
      end
    end
  end

  test "what could not be sent can be sent again at once: Enter in a text field" do
    visit_loaded "/deals/301"
    hold_the_drawing
    fill_in "Task", with: "Call back"
    press_in_time do
      offline { key "keyDown"; key "keyUp"; assert_answered 1 }
      key "keyDown"
      key "keyUp"
      assert_answered 2
      draw
    end
    assert_text "Task added"
    assert_equal 1, Task.where(title: "Call back").count
  end

  test "Enter on two buttons with Tab between them presses both, and twice on one presses it twice" do
    put "<div><button type='button'>One</button><button type='button'>Two</button></div>"
    page.execute_script("window.thing.querySelector('button').focus()")
    press_in_time do
      2.times { key "keyDown"; key "keyUp" }
      assert_equal 2, pressed
      page.driver.browser.action.send_keys(:tab).perform
      key "keyDown"
      key "keyUp"
      assert_equal 3, pressed
    end
  end

  { "Enter and then Space" => %w[ Enter Space ], "Space and then Enter" => %w[ Space Enter ] }.each do |name, codes|
    test "#{name} press only what had the focus at first" do
      put "<button type='button'>One</button>"
      press_in_time do
        codes.each do |code|
          page.execute_script("window.thing.focus()")
          key "keyDown", code: code
          key "keyUp", code: code
          put "<button type='button'>One</button>"
        end
      end
      assert_equal 1, pressed
    end

    test "#{name} on one button press it twice" do
      put "<button type='button'>One</button>"
      page.execute_script("window.thing.focus()")
      press_in_time { codes.each { |code| key "keyDown", code: code; key "keyUp", code: code } }
      assert_equal 2, pressed
    end
  end

  test "what is typed and sent with Enter just after Enter on Edit is saved" do
    visit_loaded "/contacts/201"
    page.execute_script("document.querySelector(\"[aria-label='Edit Phone']\").focus()")
    press_in_time do
      key "keyDown"
      key "keyUp"
      assert_selector "input[type=tel]:focus"
      page.driver.browser.action.send_keys("99").perform
      key "keyDown"
      key "keyUp"
    end
    assert_no_selector "input[type=tel]"
    assert_match(/\A99/, contacts(:jordan).reload.phone)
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

    {
      "address" => "window.thing.setAttribute('action', '/two')",
      "hidden field" => "window.thing.querySelector('[name=outcome]').value = 'lost'",
      "value" => "window.thing.querySelector('button').value = 'two'",
      "label" => "window.thing.querySelector('button').setAttribute('aria-label', 'Two')"
    }.each do |what, change|
      test "a button that now does something else is not pressed again: another #{what}, #{kind}" do
        put "<form action='/one'><input type='hidden' name='outcome' value='won'><button type='button' value='one'>One</button></form>"
        press_in_time do
          press [ 60, 60 ], kind
          page.execute_script(change)
          press [ 60, 60 ], kind
        end
        assert_equal 1, pressed
      end
    end

    { "data-quick-press" => 3, "" => 1 }.each do |mark, times|
      test "a button whose label changes with each press is pressed #{times} times in three#{" with #{mark}" if mark.present?}: #{kind}" do
        put "<button type='button' #{mark} aria-label='0'>One</button>"
        page.execute_script("window.thing.addEventListener('click', () => { window.thing.ariaLabel = Number(window.thing.ariaLabel) + 1 })")
        press_in_time { 3.times { press [ 60, 60 ], kind } }
        assert_equal times, pressed
      end
    end

    test "a new security token does not make it another button: #{kind}" do
      put "<form action='/one'><input type='hidden' name='authenticity_token' value='a'><button type='button'>One</button></form>"
      press_in_time do
        press [ 60, 60 ], kind
        page.execute_script("window.thing.querySelector('input').value = 'b'")
        press [ 60, 60 ], kind
      end
      assert_equal 2, pressed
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

  test "the half second begins when the first press is let go: mouse" do
    put "<button type='button'>One</button>"
    press_in_time do
      page.driver.browser.action(duration: 0).move_to_location(60, 60).click_and_hold.perform
      hold_on
      page.driver.browser.action(duration: 0).release.perform
      put "<button type='button'>Two</button>"
      press [ 60, 60 ], :mouse
    end
    assert_equal 1, pressed
  end

  test "the half second begins when the first press is let go: touch" do
    put "<button type='button'>One</button>"
    press_in_time do
      touch_screen true
      touch "touchStart", [ { x: 60, y: 60 } ]
      hold_on
      touch "touchEnd", []
      put "<button type='button'>Two</button>"
      press [ 60, 60 ], :touch
    end
    assert_equal 1, pressed
  end

  test "the half second begins when the first press is let go: Enter" do
    put "<button type='button'>One</button>"
    press_in_time do
      page.execute_script("window.thing.focus()")
      key "keyDown"
      hold_on
      key "keyUp"
      put "<button type='button'>Two</button>"
      page.execute_script("window.thing.focus()")
      key "keyDown"
      key "keyUp"
    end
    assert_equal 1, pressed
  end

  # A hand can slide on a button and still press it.
  { "a little" => 54, "far" => 80 }.each do |how, to|
    test "a press that slid on its button counts as the first one: #{how}" do
      [ 40, to ].each do |again|
        put "<button type='button'>One</button>"
        page.execute_script("window.pressed = 0")
        press_in_time do
          slide 40, to
          assert_equal 1, pressed
          put "<button type='button'>One</button>"
          press [ again, 60 ], :mouse
        end
        assert_equal 1, pressed, "pressed again at #{again}"
      end
    end

    test "an ignored press that slid does not let the third one through: #{how}" do
      put "<button type='button'>One</button>"
      press_in_time do
        press [ 40, 60 ], :mouse
        put "<button type='button'>One</button>"
        slide 40, to
        press [ 40, 60 ], :mouse
      end
      assert_equal 1, pressed
    end
  end

  test "a press just after dragging from the same spot is a press" do
    put "<p>Words</p>"
    press_in_time do
      page.driver.browser.action(duration: 0).move_to_location(60, 60).click_and_hold.move_to_location(140, 60).release.perform
      put "<button type='button'>One</button>"
      press [ 60, 60 ], :mouse
    end
    assert_equal 1, pressed
  end

  test "a tap just after scrolling from the same spot is a tap" do
    open_at "390", :touch, "/contacts"
    x, y = page.evaluate_script(<<~JS)
      (() => {
        const box = document.querySelector("tr[data-row-link-url]").getBoundingClientRect()
        window.cancelled = 0
        window.addEventListener("pointercancel", () => { window.cancelled += 1 }, true)
        return [Math.round(box.x + 60), Math.round(box.y + box.height / 2)]
      })()
    JS
    press_in_time do
      touch "touchStart", [ { x: x, y: y } ]
      (20..160).step(20) { |way| touch "touchMove", [ { x: x, y: y - way } ] }
      touch "touchEnd", []
      assert_equal 1, page.evaluate_script("window.cancelled")
      assert_operator page.evaluate_script("scrollY"), :>, 30
      press [ x, y ], :touch
      assert_current_path %r{\A/contacts/\d+\z}
    end
  end

  # In a window that holds a whole page of the list, so that the same button
  # comes to lie at the same spot.
  { "Next" => [ 1, 2, 3 ], "Previous" => [ 3, 2, 1 ] }.each do |name, (from, middle, to)|
    %i[ mouse touch ].each do |kind|
      test "#{name} pressed twice quickly turns two pages: #{kind}" do
        170.times { |n| Contact.create!(first_name: "Page", last_name: n.to_s.rjust(3, "0"), owner: users(:owner)) }
        open_at "tall", kind, "/contacts?page=#{from}"
        box = find_link(name).native.rect
        spot = [ (box.x + box.width / 2).round, (box.y + box.height / 2).round ]
        press_in_time do
          press spot, kind
          assert_text "Page #{middle} of 4"
          assert_no_selector "html[aria-busy]"
          assert_equal name, page.evaluate_script("document.elementFromPoint(...arguments[0]).textContent", spot)
          press spot, kind
          assert_text "Page #{to} of 4"
        end
      end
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

  test "quick presses are for controls that send nothing" do
    [ "<button>", "<button type=button data-sends>", "<a href='#' data-turbo-method=post>" ].each do |tag|
      put tag.sub(">", " data-quick-press>") + "One"
      page.execute_script(<<~JS)
        window.count = 0
        window.thing.addEventListener("click", event => {
          event.preventDefault()
          event.stopPropagation()
          window.thing.ariaLabel = String(++window.count)
        })
      JS
      press_in_time { 2.times { press [ 30, 30 ], :mouse } }
      assert_equal 1, page.evaluate_script("window.count"), tag
    end
    page.execute_script("window.pressed = 0")
    put "<div data-quick-press><button type=button>One</button></div>"
    press_in_time do
      press [ 60, 60 ], :mouse
      page.execute_script("window.thing.firstChild.ariaLabel = 'Two'")
      press [ 60, 60 ], :mouse
    end
    assert_equal 1, pressed
  end

  test "a native submit counts once" do
    put "<form data-turbo=false><button>Go</button></form>"
    page.execute_script(<<~JS)
      // Observe the native submit before the test cancels navigation.
      window.addEventListener("submit", event => event.preventDefault())
    JS
    %w[ click Enter Space ].repeated_permutation(2) do |pair|
      page.execute_script("window.pressed = 0; window.thing.querySelector('button').focus()")
      press_in_time do
        pair.each do |how|
          if how == "click"
            press [ 60, 60 ], :mouse
          else
            key "keyDown", code: how
            key "keyUp", code: how
          end
        end
      end
      assert_equal 1, pressed, pair.inspect
    end
  end

  test "a drag leaves no press for the next page" do
    put "<button type=button>One</button>"
    slide 40, 150
    page.execute_script("window.dispatchEvent(new PageTransitionEvent('pagehide'))")
    assert_nil page.evaluate_script("sessionStorage.getItem('rapport:pressed')")
  end

  %i[ mouse enter ].each do |start|
    test "mixed presses judge the new button at the second press starting with #{start}" do
      [ 20, 220 ].each do |left|
        put "<button type=button>One</button>"
        page.execute_script("window.pressed = 0; window.thing.focus()")
        enter = -> { key "keyDown"; key "keyUp" }
        press_in_time do
          start == :mouse ? press([ 60, 60 ], :mouse) : enter.call
          put "<button type=button>Two</button>"
          page.execute_script("window.thing.style.left = arguments[0] + 'px'; window.thing.focus()", left)
          start == :mouse ? enter.call : press([ left + 40, 60 ], :mouse)
        end
        assert_equal left == 20 ? 1 : 2, pressed
      end
    end
  end

  test "mixed presses follow a button that moved before the click" do
    put "<button type=button>One</button>"
    page.execute_script("window.thing.focus()")
    press_in_time do
      key "keyDown"
      key "keyUp"
      page.execute_script(<<~JS)
        window.thing.style.left = "220px"
        window.thing.ariaLabel = "Two"
      JS
      press [ 260, 60 ], :mouse
      assert_equal 1, pressed
      page.execute_script(<<~JS)
        const next = window.thing.cloneNode(true)
        next.style.left = "20px"
        next.addEventListener("click", () => window.pressed++)
        window.thing.after(next)
      JS
      press [ 60, 60 ], :mouse
      assert_equal 2, pressed
    end
  end

  test "a box that saves itself counts once and a row picker counts twice" do
    [ %w[box Space], %w[Space box], %w[Space Space], %w[box box], %w[label label] ].each do |first, second|
      [ [ true, 300, 1 ], [ true, 600, 2 ], [ false, 300, 2 ], [ true, 300, 2, true ] ].each do |save, gap, count, refused|
        put "<form><label><input type=checkbox #{"data-saves-itself" if save}>Pick</label></form>"
        page.execute_script(<<~JS)
          const formElement = window.thing
          formElement.id = "pick"
          const box = formElement.querySelector("input")
          window.changes = 0
          box.focus()
          box.addEventListener("change", () => {
            window.changes++
            if (box.hasAttribute("data-saves-itself")) {
              formElement.dispatchEvent(new CustomEvent("turbo:submit-start", { bubbles: true, detail: { formSubmission: { formElement } } }))
            }
          })
        JS
        press_box = {
          "Space" => -> { key "keyDown", code: "Space"; key "keyUp", code: "Space" },
          "box" => pressing("#pick input", :mouse),
          "label" => pressing("#pick label", :mouse)
        }
        page.execute_script(<<~JS)
          window.at = (window.at || performance.now()) + 1000
          Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() { return window.at } })
        JS
        press_box.fetch(first).call
        if refused
          page.execute_script(<<~JS)
            const formElement = window.thing
            const detail = { formSubmission: { formElement }, success: false }
            formElement.dispatchEvent(new CustomEvent("turbo:submit-end", { bubbles: true, detail }))
          JS
        end
        page.execute_script("window.at += arguments[0]", gap)
        press_box.fetch(second).call
        assert_equal count, page.evaluate_script("window.changes"), [ first, second, save, gap, refused ].inspect
      end
    end
  end

  private
    def open_at(width, kind, path)
      page.driver.browser.manage.window.resize_to(*SIZES.fetch(width))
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

    # However slow the computer is, a page loaded in the block opens a quarter of
    # a second after the press before it, and stays there until endTheHalfSecond.
    # endTheFirstWait runs the first timer that would end it, if that still counts.
    def stop_the_clock_after_a_load(&)
      in_new_pages(<<~JS, &)
        const at = sessionStorage.getItem("rapport:pressed")
        if (at) {
          const { setTimeout: set, clearTimeout: clear } = window
          const now = Date.now
          const waits = []
          Date.now = () => Number(at) + 250
          window.setTimeout = (run, wait, ...rest) => {
            if (!String(run).includes("just-answered")) return set(run, wait, ...rest)
            waits.push(run)
            return -waits.length
          }
          window.clearTimeout = (id) => { id < 0 ? waits[-id - 1] = null : clear(id) }
          window.endTheFirstWait = () => waits[0]?.()
          window.endTheHalfSecond = () => {
            Object.assign(window, { setTimeout: set, clearTimeout: clear })
            Date.now = now
            waits.forEach((run) => run?.())
          }
        }
      JS
    end

    def in_new_pages(source)
      script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source:)
      yield
    ensure
      page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"])
    end

    # However slow the computer is, the presses in the block come a quarter of a
    # second after one another by the page's own clock.
    def press_in_time
      a_moment_later
      page.execute_script(<<~JS)
        window.at = performance.now() + window.eventsAhead
        if (!window.tickPress) {
          window.tickPress = () => { window.at += 250 }
          for (const type of ["pointerdown", "keydown"]) window.addEventListener(type, window.tickPress, true)
        }
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get() { return window.at } })
      JS
      yield
    end

    # Every answer waits to be drawn until draw, however fast the computer is.
    def hold_the_drawing
      page.execute_script(<<~JS)
        window.sent = []
        document.addEventListener("turbo:submit-start", (event) => window.sent.push(event.target.action))
        window.answered = 0
        window.drawings = []
        document.addEventListener("turbo:submit-end", () => { window.answered += 1 })
        window.holding = true
        document.addEventListener("turbo:before-render", (event) => {
          if (!window.holding) return
          event.preventDefault()
          window.drawings.push(event.detail.resume)
        })
        document.addEventListener("turbo:before-stream-render", ({ detail }) => {
          const { render } = detail
          detail.render = async (stream) => {
            if (window.holding) await new Promise((drawn) => window.drawings.push(drawn))
            return render(stream)
          }
        })
      JS
    end

    def draw = page.execute_script("window.holding = false; window.drawings.forEach((go) => go())")

    def assert_answered(times)
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "not answered yet" unless page.evaluate_script("window.answered") == times
      end
    end

    # Presses the same control at the same spot each time.
    def pressing(selector, kind)
      spot = page.evaluate_script(<<~JS, selector)
        (() => {
          const control = document.querySelector(arguments[0])
          control.scrollIntoView({ block: "center", behavior: "instant" })
          const box = control.getBoundingClientRect()
          return [Math.round(box.x + box.width / 2), Math.round(box.y + box.height / 2)]
        })()
      JS
      -> { press spot, kind }
    end

    def offline
      page.driver.browser.execute_cdp("Network.enable")
      page.driver.browser.execute_cdp("Network.emulateNetworkConditions", offline: true, latency: 0, downloadThroughput: -1, uploadThroughput: -1)
      yield
    ensure
      page.driver.browser.execute_cdp("Network.emulateNetworkConditions", offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1)
      page.driver.browser.execute_cdp("Network.disable")
    end

    # What is down stays down for most of a half second.
    def hold_on = page.execute_script("window.at += 400")

    def press((x, y), kind)
      if kind == :touch
        touch_screen true
        touch "touchStart", [ { x: x, y: y } ]
        touch "touchEnd", []
      else
        page.driver.browser.action(duration: 0).move_to_location(x, y).click.perform
      end
    end

    # The button goes down at one place and up at another.
    def slide(from, to)
      page.driver.browser.action(duration: 0).move_to_location(from, 60).click_and_hold.move_to_location(to, 60).release.perform
    end

    def key(type, code: "Enter", **options)
      sign, text, number = code == "Enter" ? [ "Enter", "\r", 13 ] : [ " ", " ", 32 ]
      options[:text] = text if type == "keyDown"
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", type: type, key: sign, code: code, windowsVirtualKeyCode: number, **options)
    end

    # Every form sent and every page asked for.
    def record_sent
      page.execute_script(<<~JS)
        window.sent = []
        document.addEventListener("turbo:submit-start", (event) => window.sent.push(event.target.action))
        document.addEventListener("turbo:before-visit", (event) => window.sent.push(event.detail.url))
      JS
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
