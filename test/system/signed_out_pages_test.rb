require "application_system_test_case"

# Once a person is signed out, the sign-in page is all that shows
# (app/javascript/signed_in.js and authentication.rb).
class SignedOutPagesTest < ApplicationSystemTestCase
  NOTE = "You are signed out. Sign in again to go on; what you typed is still here."
  UNKNOWN = "Could not check that you are still signed in. The page is hidden until that is known."
  PRIVATE = "Jordan Ellis"
  TYPED = "Typed by the owner"
  NO_STORE = 'Object.defineProperty(window, "localStorage", { get() { throw new DOMException("", "SecurityError") } })'

  setup do
    @owner = users(:owner)
    @contact = contacts(:jordan)
    @scripts = []
    @undo = []
  end

  teardown do
    @undo.each(&:call)
    @scripts.each { |id| browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: id) }
    (page.windows - [ page.windows.first ]).each(&:close)
  end

  # The browser may show a page again as it was left, or from its file store. The
  # pages are kept out of the store, and they ask before they show. Each is enough.
  { "as it was left" => false, "from the file store" => true }.each do |how, unkept|
    { "both" => [], "only no-store" => [ :asking ], "only asking" => [ :no_store ] }.each do |halves, without|
      test "Back and Forward after Sign out show the sign-in page (#{how}, #{halves})" do
        do_without(*without)
        unkept_pages if unkept
        sign_in @owner
        watch_for PRIVATE
        load_in_full contact_path(@contact), companies_path, contact_path(@contact)
        click_button "Sign out"
        assert_selector "h1", text: "Sign in"

        start_watching
        [ -1, -1, -1, 1, 1, -1, -1, -1 ].each { |step| go step }
        assert_equal 0, times_seen
        assert_equal !unkept, page.evaluate_script("!!sessionStorage.kept") if without == [ :no_store ]
      end
    end
  end

  { "in another tab" => :sign_out_elsewhere, "by time" => :expire, "by an owner" => :deactivate }.each do |how, way|
    test "Back after the session ended #{how} shows the sign-in page" do
      sign_in users(:member)
      watch_for PRIVATE
      load_in_full contact_path(@contact), companies_path, tasks_path
      send way
      start_watching
      [ -1, -1, 1 ].each { |step| go step }
      assert_equal 0, times_seen
    end
  end

  # Nothing was asked of the server since the session ended, and the tab was in use
  # all along.
  { "in another tab" => :sign_out_elsewhere, "by time" => :expire, "by an owner" => :deactivate }.each do |how, way|
    test "Back within the app after the session ended #{how} shows the sign-in page" do
      sign_in users(:member)
      watch_for PRIVATE
      load_in_full contact_path(@contact)
      follow "Companies"
      send way
      start_watching
      go(-1)
      assert_equal 0, times_seen
    end
  end

  test "Back and Forward within the app show the kept pages to the person still signed in" do
    sign_in @owner
    load_in_full contact_path(@contact)
    page.execute_script("document.body.dataset.first = true; window.sameDocument = true; window.scrollTo(0, 120)")
    follow "Companies"
    follow "Tasks"
    page.execute_script("window.history.go(-2)")
    assert_selector "h1", text: PRIVATE
    assert_selector "body[data-first]"
    assert_no_selector "html.put-away"
    assert_equal 120, page.evaluate_script("window.scrollY")
    page.go_forward
    assert_selector "h1", text: "Companies"
    assert page.evaluate_script("window.sameDocument")
  end

  test "Back within the app offers to load again when nobody can say who is signed in" do
    sign_in @owner
    load_in_full contact_path(@contact)
    follow "Companies"
    answer_the_check_with "Promise.reject(new TypeError())"
    page.go_back
    assert_text UNKNOWN
    come_back # asks again
    assert_selector ".put-away-note", count: 1
    assert_no_text PRIVATE
    assert_no_selector "h1"
    click_button "Load the page again"
    assert_selector "h1", text: PRIVATE
  end

  # Turbo draws nothing while a kept page waits, so each way out must let go of it.
  { "coming back to the tab" => :come_back, "the button" => :load_again }.each do |how, way|
    test "Back that got no answer leads to its page once there is one, by #{how}" do
      sign_in @owner
      load_in_full contact_path(@contact)
      follow "Companies"
      answer_the_check_with "Promise.reject(new TypeError())"
      watch_addresses
      page.go_back
      assert_text UNKNOWN
      page.execute_script("window.fetch = window.sent")
      send way
      assert_selector "h1", text: PRIVATE
      assert_current_path contact_path(@contact)
      assert_no_selector ".put-away-note"
      assert_no_selector "html[aria-busy], html.put-away"
      assert_equal 0, page.evaluate_script("Number(sessionStorage.astray || 0)")
      follow "Tasks"
      assert_current_path tasks_path
    end
  end

  { "Back" => [ "window.history.back()", :contact ], "Forward" => [ "window.history.forward()", :tasks ],
    "a link" => [ "document.querySelector('.sidebar a[href=\"/deals\"]').click()", :deals ] }.each do |what, (press, wanted)|
    test "#{what} while a kept page waits leads where it says" do
      sign_in @owner
      load_in_full contact_path(@contact)
      follow "Companies"
      follow "Tasks"
      watch_addresses
      answer_the_check_with "new Promise((done) => setTimeout(done, 600)).then(() => send(input, options))"
      page.go_back
      assert_selector "body[data-checked]"
      page.execute_script(press)
      assert_current_path({ contact: contact_path(@contact), tasks: tasks_path, deals: deals_path }[wanted])
      assert_selector "h1", text: { contact: PRIVATE, tasks: "Tasks", deals: "Deals" }[wanted]
      assert_no_selector "html[aria-busy], html.put-away"
      assert_equal 0, page.evaluate_script("Number(sessionStorage.astray || 0)")
      follow "Contacts"
      assert_current_path contacts_path
    end
  end

  test "a page drawn while nobody can say who is signed in is hidden behind the note too" do
    sign_in @owner
    load_in_full contact_path(@contact)
    answer_the_check_with "Promise.reject(new TypeError())"
    page.execute_script(<<~JS)
      const next = window.fetch
      window.fetch = async (input, options) => {
        if (String(input.url || input).endsWith("/tasks")) await new Promise((done) => setTimeout(done, 600))
        return next(input, options)
      }
      document.addEventListener("turbo:render", () => document.documentElement.dataset.drawn = true)
      document.querySelector('.sidebar a[href="/tasks"]').click()
      window.dispatchEvent(new StorageEvent("storage", { key: "rapport:signed-in", newValue: null }))
    JS
    assert_text UNKNOWN
    assert_selector "html[data-drawn]"
    assert_text UNKNOWN
    assert_equal "rapport", page.title
    assert_no_selector "h1"
    page.execute_script("window.fetch = window.sent")
    come_back
    assert_selector "h1", text: "Tasks"
    assert_match "Tasks", page.title
    assert_current_path tasks_path
  end

  { "a yes" => true, "no answer" => false }.each do |what, yes|
    test "a kept page's title waits with it for #{what}" do
      sign_in @owner
      load_in_full contact_path(@contact)
      kept = page.title
      follow "Companies"
      in_sight = page.title
      answer = "new Promise((done) => setTimeout(done, 600)).then(() => #{yes ? "send(input, options)" : "{ throw new TypeError() }"})"
      answer_the_check_with "(sessionStorage.title = document.title, #{answer})"
      page.go_back
      assert_selector "body[data-checked]"
      assert_equal in_sight, page.evaluate_script("sessionStorage.title")
      yes ? assert_selector("h1", text: PRIVATE) : assert_text(UNKNOWN)
      assert_equal yes ? kept : "rapport", page.title
    end
  end

  test "the note leads on to the link pressed while a kept page waited" do
    sign_in @owner
    load_in_full contact_path(@contact)
    follow "Companies"
    answer_the_check_with "new Promise((_, refuse) => setTimeout(() => refuse(new TypeError()), 600))"
    page.go_back
    assert_selector "body[data-checked]"
    page.execute_script("document.querySelector('.sidebar a[href=\"/deals\"]').click()")
    assert_text UNKNOWN
    click_button "Load the page again"
    assert_selector "h1", text: "Deals"
    assert_current_path deals_path
  end

  test "Back shows the page again at once to the person still signed in" do
    do_without :no_store
    sign_in @owner
    load_in_full contact_path(@contact), companies_path
    page.go_back
    assert_selector "h1", text: PRIVATE
    assert_no_selector "html.put-away"
    assert_match PRIVATE, page.title
  end

  test "a page shown again asks once, also when it gets the focus with that" do
    do_without :no_store
    on_every_page 'window.addEventListener("pageshow", ({ persisted }) => { if (persisted) window.dispatchEvent(new Event("focus")) }, true)'
    sign_in @owner
    load_in_full contact_path(@contact)
    title = page.title
    load_in_full companies_path
    page.go_back
    assert_selector "h1", text: PRIVATE
    assert_no_selector "html.put-away"
    assert_equal title, page.title
  end

  # An answer that was late, say, had another tab tell of somebody else.
  test "a page hidden while it asks is asked about again and comes back" do
    sign_in @owner
    load_in_full contact_path(@contact)
    answer_the_check_with "new Promise((done) => setTimeout(done, 300)).then(() => send(input, options))"
    come_back
    page.execute_script('window.dispatchEvent(new StorageEvent("storage", { key: "rapport:signed-in", newValue: "0" }))')
    assert_selector "html.put-away"
    assert_no_selector "html.put-away"
    assert_selector "h1", text: PRIVATE
  end

  test "another person who signs in is not shown the first one's page" do
    do_without :no_store
    sign_in @owner
    load_in_full users_path
    assert_link "Add a member"
    Session.last.update!(user: users(:member))
    come_back
    assert_selector ".sidebar__member", text: users(:member).name
    assert_no_link "Add a member"
  end

  # Chrome keeps what was typed with the entry in its history, whoever typed it.
  { "as they were left" => [ false, :no_store ], "from the file store" => [ true, :no_store ], "loaded anew" => [ true ] }.each do |how, (unkept, *without)|
    test "another person who goes Back finds nothing the first one typed (pages #{how})" do
      do_without(*without)
      unkept_pages if unkept
      sign_in @owner
      watch_for PRIVATE
      load_in_full contact_path(@contact)
      find("[name='activity[body]']").set(TYPED)
      load_in_full edit_contact_path(@contact)
      fill_in "Title", with: TYPED
      load_in_full companies_path
      click_button "Sign out"
      sign_in_here users(:member)

      [ companies_path, edit_contact_path(@contact), contact_path(@contact) ].each do |path|
        go_back_to path
        assert_selector ".sidebar__member", text: users(:member).name
        assert_no_selector "html.put-away"
        held = page.evaluate_script("[ ...document.querySelectorAll('input, textarea') ].map(({ value }) => value)")
        assert_not_includes held, TYPED, path
      end
    end
  end

  { "as it was left" => false, "from the file store" => true }.each do |how, unkept|
    test "Back to the sign-in page finds nothing typed there (page #{how})" do
      unkept_pages if unkept
      visit new_session_path
      fill_in "Email address", with: @owner.email_address
      fill_in "Password", with: "password123"
      load_in_full new_session_path(next: 1)
      page.go_back
      assert_current_path new_session_path
      assert_field "Email address", with: ""
      assert_field "Password", with: ""
    end
  end

  # Turbo keeps the pages it has shown, too.
  test "Back after a link led to the sign-in page shows the sign-in page" do
    sign_in @owner
    watch_for PRIVATE
    load_in_full contact_path(@contact)
    click_link "Companies", match: :first
    assert_selector "h1", text: "Companies"
    Session.delete_all
    a_moment_later
    click_link "Tasks", match: :first
    assert_selector "h1", text: "Sign in"
    start_watching
    [ -1, -1 ].each { |step| go step }
    assert_equal 0, times_seen
  end

  # Turbo could show the copy it kept until the answer is there, which is late here.
  test "a link to a page seen before does not show it once the session has ended" do
    sign_in @owner
    load_in_full contacts_path
    a_moment_later
    click_link PRIVATE, match: :first
    assert_selector "h1", text: PRIVATE
    follow "Contacts"
    watch_for_in_this_page PRIVATE
    page.execute_script(<<~JS)
      const send = window.fetch
      window.fetch = async (...request) => { await new Promise((done) => setTimeout(done, 600)); return send(...request) }
    JS
    Session.delete_all
    a_moment_later
    start_watching
    click_link PRIVATE, match: :first
    assert_selector "h1", text: "Sign in"
    assert_equal 0, times_seen
  end

  # The tab is out of sight meanwhile. The answer to the check comes late.
  { "another person signed in" => [ :sign_in_another, false ], "another person signed in, unheard" => [ :sign_in_another, true ],
    "another person signed in by a page loaded in full" => [ :sign_in_another_in_full, false ],
    "Sign out" => [ :press_sign_out, false ], "Sign out, unheard" => [ :press_sign_out, true ] }.each do |what, (way, unheard)|
    test "a tab come back to after #{what} never shows what was typed there" do
      on_every_page 'window.addEventListener("storage", (event) => event.stopImmediatePropagation())' if unheard
      watch_drafts
      draft_in_a_tab_left_for_another(hides: way != :press_sign_out && !unheard) { send way }
      assert_selector "h1", text: way == :press_sign_out ? "Sign in" : PRIVATE
      assert_no_selector "html.put-away"
      assert_field "activity[body]", with: "" unless way == :press_sign_out
      assert_equal 0, page.evaluate_script("Number(sessionStorage.drafts || 0)")
    end
  end

  # The tabs share who is signed in, unless the browser's store refuses.
  { "the store is full" => :fill_the_store, "the store takes nothing" => :stop_the_store, "the other tab may not use the store" => :refuse_the_store,
    "the shared value is gone" => :lose_the_value, "this tab may not read the store" => :refuse_to_read }.each do |what, way|
    test "a tab come back to after another person signed in never shows what was typed there when #{what}" do
      on_every_page 'window.addEventListener("storage", (event) => event.stopImmediatePropagation())' if way == :lose_the_value
      watch_drafts
      draft_in_a_tab_left_for_another(hides: %i[ fill_the_store stop_the_store ].include?(way), before: -> { send way if way == :refuse_to_read }) do
        send way unless way == :refuse_to_read
        sign_in_another
        page.execute_script("localStorage.removeItem('rapport:signed-in')") if way == :lose_the_value
      end
      assert_selector "h1", text: PRIVATE
      assert_no_selector "html.put-away"
      assert_field "activity[body]", with: ""
      assert_equal 0, page.evaluate_script("Number(sessionStorage.drafts || 0)")
    end
  end

  test "a tab whose shared value goes is hidden there and then, and comes back with what was typed" do
    watch_drafts
    draft_in_a_tab_left_for_another(hides: true) { visit companies_path; page.execute_script("localStorage.clear()") }
    assert_no_selector "html.put-away"
    assert_field "activity[body]", with: TYPED
  end

  test "a tab come back to by the same person stays in sight and asks once" do
    watch_drafts
    draft_in_a_tab_left_for_another { visit companies_path }
    assert_selector "body[data-answered]"
    assert_field "activity[body]", with: TYPED
    assert_operator page.evaluate_script("Number(sessionStorage.drafts || 0)"), :>, 0
    assert_equal [ 1, 0 ], page.evaluate_script("[ window.asked, Number(sessionStorage.hidden || 0) ]")
  end

  test "Sign out takes the browser's other tabs to the sign-in page" do
    do_without :asking # which would do it once the tab is looked at
    sign_in @owner
    load_in_full contact_path(@contact)
    in_another_tab { click_button "Sign out"; assert_selector "h1", text: "Sign in" }
    assert_selector "h1", text: "Sign in"
  end

  test "a page asks when the person comes back to it" do
    sign_in @owner
    load_in_full contact_path(@contact)
    Session.delete_all
    come_back
    assert_selector "h1", text: "Sign in"
  end

  test "a page in sight stays when coming back to it gets no answer" do
    sign_in @owner
    load_in_full contact_path(@contact)
    answer_the_check_with "Promise.reject(new TypeError())"
    come_back
    assert_selector "body[data-checked]"
    assert_selector "h1", text: PRIVATE
    assert_no_selector "html.put-away"
  end

  # What is typed there stays, and is saved once the person is signed in again.
  test "a field's form keeps what was typed while the session ended" do
    with_forgery_protection
    sign_in @owner
    load_in_full contact_path(@contact)
    find("a[aria-label='Edit Title']").click
    fill_in "Title", with: "Director of everything"
    Session.delete_all
    a_moment_later
    click_button "Save"
    assert_text NOTE
    assert_field "Title", with: "Director of everything"
    assert_no_text "Content missing"

    window = window_opened_by { click_link "Sign in" }
    within_window(window) { sign_in_here @owner }
    come_back
    assert_no_text NOTE
    assert_field "Title", with: "Director of everything"
    a_moment_later
    click_button "Save"
    assert_selector "a[aria-label='Edit Title']", text: "Director of everything"
    assert_equal "Director of everything", @contact.reload.title
  end

  test "the quick search says that the person is signed out" do
    sign_in @owner
    load_in_full contacts_path
    find("body").send_keys("/")
    fill_in "global-search", with: "jor"
    assert_selector "a.search-result", text: PRIVATE
    Session.delete_all
    fill_in "global-search", with: "maya"
    within("dialog[open]") { assert_text NOTE }
    assert_no_text "Content missing"
  end

  # The page is left with something of its own open, and nobody can say who is signed
  # in on the return. The note must be the one that takes the presses.
  { "the quick search" => :open_search, "the list of shortcuts" => :open_shortcuts, "the board's question" => :open_lost,
    "a question of the page" => :open_question, "a popover" => :open_popover, "a question in a popover" => :open_question_in_popover,
    "the template menu" => :open_templates, "the drawer" => :open_drawer }.each do |what, way|
    { "a click" => -> { find(".put-away-note button").click }, "Enter, after Tab and a click beside it" => -> { active_element.send_keys(:enter) } }.each do |how, press|
      test "the note can be used over #{what}, by #{how}" do
        sign_in @owner
        send way
        field = page.evaluate_script("document.activeElement.matches('input, textarea')")
        active_element.send_keys(TYPED) if field
        nobody_can_say
        assert_text UNKNOWN
        assert_equal "Load the page again", page.evaluate_script("document.activeElement.textContent")
        active_element.send_keys(:escape, "/", "?", :escape, [ :control, "k" ], :escape)
        assert_text UNKNOWN
        in_sight = page.evaluate_script(<<~JS)
          [ ...document.querySelectorAll("body *") ].filter((one) => getComputedStyle(one).visibility === "visible" && !one.closest(".put-away-note")).length
        JS
        assert_equal 0, in_sight

        move_about if how.start_with?("Enter")
        Session.last.update!(user: users(:member)) # Another request's answer would now load the page anew.
        page.execute_script("document.documentElement.dataset.before = true")
        assert_no_selector "html.just-answered"
        a_moment_later
        instance_exec(&press)
        assert_no_selector "html[data-before]"
        assert_selector ".sidebar__member", text: users(:member).name, visible: :all
        assert_no_selector ".put-away-note"
        assert_no_selector "dialog[open]"
        held = page.evaluate_script("[ ...document.querySelectorAll('input, textarea') ].map(({ value }) => value)")
        assert_not_includes held, TYPED
      end
    end

    test "#{what} is as it was after the note, once there is an answer" do
      sign_in @owner
      send way
      state = <<~JS
        [ [ ...document.querySelectorAll("dialog[open], :popover-open, details[open], .sidebar.is-open") ].map(({ className }) => className),
          [ ...document.querySelectorAll("input, textarea") ].map(({ value }) => value),
          document.activeElement.outerHTML ]
      JS
      active = page.evaluate_script("document.activeElement")
      active.send_keys(TYPED) if active.tag_name.in?(%w[ input textarea ])
      before = page.evaluate_script(state)
      nobody_can_say
      assert_text UNKNOWN
      active_element.send_keys(:escape)
      move_about
      page.execute_script("window.fetch = window.sent")
      come_back
      assert_no_selector ".put-away-note"
      assert_no_selector "html.put-away"
      assert_equal before, page.evaluate_script(state)
    end
  end

  # A press just before may have been the first of a double one (double_press.js), and
  # the page may still wait half a second after another (.just-answered).
  { "just after a press on the page" => false, "in the half second after an answer" => true }.each do |what, waiting|
    { "Enter" => -> { key "Enter" }, "Space" => -> { key "Space" }, "a mouse" => -> { press_note :mouse }, "a finger" => -> { press_note :touch } }.each do |how, press|
      test "the note takes the first press, by #{how}, #{what}" do
        sign_in @owner
        leave_a_press_before_the_note
        page.execute_script("document.documentElement.classList.add('just-answered')") if waiting
        count_note_presses
        instance_exec(&press)
        assert_equal 1, page.evaluate_script("window.notePresses")
      end
    end
  end

  %w[ Enter Space ].each do |code|
    test "#{code} held down presses the note once, and not at all if it began before" do
      sign_in @owner
      leave_a_press_before_the_note
      count_note_presses
      hold code, began_before: true
      assert_equal 0, page.evaluate_script("window.notePresses")
      hold code
      assert_equal 1, page.evaluate_script("window.notePresses")
    end
  end

  # Chrome makes one request of two loads this close, Firefox two. So the loads asked
  # for are counted, and none is made.
  { "clicks" => %i[ mouse mouse ], "keys" => %i[ enter space ], "a click and a key" => %i[ mouse enter ] }.each do |what, presses|
    test "two quick #{what} on the note load the page once, and a later press again" do
      sign_in @owner
      load_in_full contact_path(@contact)
      nobody_can_say
      assert_on_button
      page.execute_script(<<~JS)
        window.loads = 0
        navigation.addEventListener("navigate", (event) => { event.preventDefault(); window.loads += 1 })
        window.at = performance.now() + 1000
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get: () => window.at })
      JS
      [ [ 0, 1 ], [ 60, 1 ], [ 499, 1 ], [ 500, 2 ] ].zip(presses.cycle) do |(after, loads), press|
        page.execute_script("window.first ??= window.at; window.at = window.first + arguments[0]", after)
        press == :mouse ? press_note(:mouse) : key(press.to_s.capitalize)
        assert_equal loads, page.evaluate_script("window.loads"), "#{after} ms after the first"
      end
    end
  end

  # So the second press of a double one acts on nothing there (shared/_press_script).
  test "the page the note loads is told of the press" do
    sign_in @owner
    load_in_full contact_path(@contact)
    nobody_can_say
    assert_on_button
    on_every_page 'window.toldOf = Date.now() - Number(sessionStorage.getItem("rapport:pressed"))'
    press_note :mouse
    assert_no_selector ".put-away-note"
    assert_selector "h1", text: PRIVATE
    assert_operator page.evaluate_script("window.toldOf"), :<, 60_000
  end

  # Of shared/_press_script, which waits until the app's own scripts run.
  test "the early presses' script does nothing on a hidden page" do
    sign_in @owner
    load_in_full contact_path(@contact)
    browser.execute_cdp("Network.enable")
    browser.execute_cdp("Network.setBlockedURLs", urls: [ "*/assets/*.js" ])
    on_every_page "try { sessionStorage.setItem('rapport:pressed', Date.now()) } catch {}"
    page.visit contact_path(@contact)
    assert_equal [ true, false, false ], page.evaluate_script(<<~JS)
      [ false, true, true ].map((hidden, at) => {
        document.documentElement.classList.toggle("put-away", hidden)
        document.documentElement.classList.add("just-answered")
        const event = at === 2 ? new PointerEvent("pointerdown", { bubbles: true, cancelable: true, pointerType: "touch" }) : new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })
        document.documentElement.dispatchEvent(event)
        return event.defaultPrevented
      })
    JS
  ensure
    browser.execute_cdp("Network.setBlockedURLs", urls: [])
    browser.execute_cdp("Network.disable")
  end

  # The browser's window was left meanwhile, say.
  test "the next key gives the note the focus it lost" do
    sign_in @owner
    load_in_full contact_path(@contact)
    nobody_can_say
    assert_on_button
    [ :tab, "x", :enter ].each do |key|
      page.execute_script("document.activeElement.blur()")
      assert_equal "BODY", page.evaluate_script("document.activeElement.tagName")
      page.driver.browser.action.send_keys(key).perform
      assert_on_button
    end
    assert_text UNKNOWN
  end

  # Android's Back, for one, closes a dialog without a key.
  test "the note stays whatever closes it" do
    sign_in @owner
    load_in_full contact_path(@contact)
    nobody_can_say
    assert_text UNKNOWN
    page.execute_script("document.querySelector('.put-away-note').close()")
    assert_selector ".put-away-note:modal"
  end

  test "keys pressed before the note do nothing to the hidden page" do
    sign_in @owner
    open_search
    active_element.send_keys(TYPED)
    answer_the_check_with "new Promise((_, refuse) => setTimeout(() => refuse(new TypeError()), 600))"
    hide_and_come_back
    assert_selector "html.put-away"
    page.driver.browser.action.send_keys("x", :escape).perform
    assert_text UNKNOWN
    assert_equal [ TYPED, true ], page.evaluate_script("[ document.querySelector('#global-search').value, document.querySelector('.search-dialog').open ]")
  end

  test "a page nobody can vouch for stays hidden and offers to load again" do
    do_without :no_store
    sign_in @owner
    load_in_full contact_path(@contact)
    answer_the_check_with "new Promise((_, refuse) => options.signal.addEventListener('abort', () => refuse(new TypeError())))"
    load_in_full companies_path
    page.go_back
    assert_selector "html.put-away"
    assert_equal "rapport", page.title
    assert_no_text PRIVATE
    assert_not_includes spoken, PRIVATE
    assert_text UNKNOWN
    assert_includes spoken, UNKNOWN
    assert_no_text PRIVATE

    click_button "Load the page again"
    assert_selector "h1", text: PRIVATE
  end

  # Chrome puts back what a form held, for the lists also where nobody chose.
  test "Back shows what another person has saved since" do
    sign_in @owner
    load_in_full edit_contact_path(@contact)
    fill_in "Title", with: "Typed and left"
    load_in_full companies_path
    @contact.update!(title: "Head of sales", owner: users(:member))
    page.go_back
    assert_current_path edit_contact_path(@contact)
    assert_field "Title", with: "Head of sales"
    assert_select "Owner", selected: users(:member).name

    deal = deals(:northstar) rescue Deal.where(status: "open").first
    stage = deal.pipeline.stages.where.not(id: deal.stage_id).first
    load_in_full deal_path(deal), companies_path
    deal.update!(stage: stage)
    page.go_back
    assert_select "Move to stage", selected: stage.name
    assert_equal stage, deal.reload.stage
  end

  private
    def browser = page.driver.browser

    def on_every_page(source)
      @scripts << browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: source)["identifier"]
    end

    # Takes one of the two halves away, to see that the other is enough.
    def do_without(*halves)
      if halves.include?(:no_store)
        ApplicationController.class_eval { alias_method :kept_out_of_store, :keep_out_of_store; define_method(:keep_out_of_store) { } }
        @undo << -> { ApplicationController.class_eval { remove_method :keep_out_of_store, :kept_out_of_store } }
      end
      on_every_page(<<~JS) if halves.include?(:asking)
        { const listen = EventTarget.prototype.addEventListener
          EventTarget.prototype.addEventListener = function (type, ...rest) {
            if (!["pagehide", "pageshow", "focus", "visibilitychange"].includes(type)) listen.call(this, type, ...rest)
          }
          performance.getEntriesByType = () => [] }
      JS
    end

    # Chrome does not keep a page as it was left while it holds a lock.
    def unkept_pages
      on_every_page 'navigator.locks.request("held", () => new Promise(() => {}))'
    end

    def load_in_full(*paths)
      paths.each do |path|
        page.execute_script("window.location.assign(arguments[0])", path)
        assert_current_path path
        assert_equal "complete", page.evaluate_async_script(<<~JS)
          const done = arguments[0], ready = () => done(document.readyState)
          document.readyState === "complete" ? ready() : window.addEventListener("load", () => setTimeout(ready), { once: true })
        JS
      end
    end

    # A link of the app, which Turbo follows.
    def follow(name)
      a_moment_later
      click_link name, match: :first
      assert_selector "h1", text: name
    end

    def go(step)
      before = page.evaluate_script("sessionStorage.arrivals")
      page.execute_script("window.history.go(arguments[0])", step)
      page.document.synchronize { raise Capybara::ElementNotFound unless page.evaluate_script("sessionStorage.arrivals") != before }
      assert_no_selector "html[aria-busy]"
      assert_selector "h1", text: "Sign in"
      assert_no_text PRIVATE
    end

    def go_back_to(path)
      page.document.synchronize do
        next if page.current_path == path
        page.execute_script("window.history.back()")
        assert_current_path path, wait: 2
      end
    rescue Minitest::Assertion
      retry
    end

    # Looks before each repaint whether the text can be read, and counts the pages
    # gone to: loaded in full, or by Turbo.
    # Slowing requestAnimationFrame delays these observations too. Native frames
    # still run, so a clean count cannot rule out a flash between callbacks.
    def watch_for(text)
      on_every_page watching(text)
    end

    def watch_for_in_this_page(text) = page.execute_script(watching(text))

    def watching(text)
      <<~JS
        window.onpageshow = window.onpopstate = ({ persisted }) => {
          if (persisted) sessionStorage.kept = true
          sessionStorage.arrivals = Number(sessionStorage.arrivals || 0) + 1
        }
        { const draw = window.requestAnimationFrame.bind(window)
          const look = () => {
            const h1 = document.querySelector("h1")
            if (sessionStorage.watching && h1?.textContent.includes(#{text.to_json}) && getComputedStyle(h1).visibility === "visible") {
              sessionStorage.seen = Number(sessionStorage.seen || 0) + 1
            }
            draw(look)
          }
          look() }
      JS
    end

    # Counts the frames that show a draft, and those that show a hidden page.
    def watch_drafts
      on_every_page(<<~JS)
        { const draw = window.requestAnimationFrame.bind(window)
          const look = () => {
            const field = document.querySelector("[name='activity[body]']")
            const count = (name) => sessionStorage[name] = Number(sessionStorage[name] || 0) + 1
            if (sessionStorage.watching && field?.value === #{TYPED.to_json} && getComputedStyle(field).visibility === "visible") count("drafts")
            if (sessionStorage.watching && document.documentElement.classList.contains("put-away")) count("hidden")
            draw(look)
          }
          look() }
      JS
    end

    # The owner types, another tab is used, and the first one is come back to.
    def draft_in_a_tab_left_for_another(hides: false, before: nil)
      sign_in @owner
      load_in_full contact_path(@contact)
      find("[name='activity[body]']").set(TYPED)
      page.execute_script(<<~JS)
        const send = window.fetch
        window.asked = 0
        window.fetch = async (input, options) => {
          if (!String(input.url || input).includes("/session/check")) return send(input, options)
          window.asked += 1
          await new Promise((done) => setTimeout(done, 450))
          return send(input, options).finally(() => document.body.dataset.answered = true)
        }
      JS
      before&.call
      out_of_sight true
      other = open_new_window
      within_window(other) { yield }
      assert_selector "html.put-away" if hides # before anybody looks
      out_of_sight false
    end

    # Headless Chrome calls every tab visible, so the page is told. From its return
    # on, what it shows is counted.
    def out_of_sight(away)
      page.execute_script(<<~JS, away)
        [ window.away ] = arguments
        Object.defineProperty(document, "hidden", { configurable: true, get: () => window.away })
        if (!window.away) sessionStorage.watching = 1
        document.dispatchEvent(new Event("visibilitychange", { bubbles: true }))
        if (!window.away) window.dispatchEvent(new Event("focus"))
      JS
    end

    # Full to the last byte, and the value a longer one than there is room for.
    def fill_the_store
      visit new_session_path
      page.execute_script(<<~JS)
        localStorage.setItem("rapport:signed-in", "")
        let more = "x".repeat(4 * 1024 * 1024), all = ""
        while (more) {
          try { localStorage.setItem("full", all + more); all += more } catch { more = more.slice(0, more.length / 2) }
        }
      JS
      @undo << -> { visit new_session_path; page.execute_script("localStorage.clear()") }
    end

    # What was written before stays there.
    def stop_the_store
      browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: 'Storage.prototype.setItem = () => { throw new DOMException("", "QuotaExceededError") }')
      visit new_session_path
    end

    def refuse_the_store
      browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: NO_STORE) # In this tab only, which is closed.
      visit new_session_path
    end

    def refuse_to_read = page.execute_script(NO_STORE)

    def lose_the_value = nil

    def load_again = click_button("Load the page again")

    # Counts how often Turbo draws the companies under a contact's address, say, and
    # the frames that show them there once nothing is being waited for.
    def watch_addresses
      page.execute_script(<<~JS)
        { const draw = window.requestAnimationFrame.bind(window)
          const count = () => {
            const h1 = document.querySelector("h1")
            const right = { Companies: "/companies", Tasks: "/tasks", Deals: "/deals", #{PRIVATE.to_json}: #{contact_path(@contact).to_json} }[h1?.textContent.trim()]
            if (right && right !== location.pathname && getComputedStyle(h1).visibility === "visible") sessionStorage.astray = Number(sessionStorage.astray || 0) + 1
          }
          const look = () => { if (!document.documentElement.ariaBusy) count(); draw(look) }
          document.addEventListener("turbo:render", count)
          look() }
      JS
    end

    def sign_in_another
      Session.delete_all
      visit new_session_path
      sign_in_here users(:member)
    end

    def sign_in_another_in_full
      Session.delete_all
      visit new_session_path
      fill_in "Email address", with: users(:member).email_address
      fill_in "Password", with: "password123"
      page.execute_script("document.querySelector('form').submit()")
      assert_selector ".sidebar__member", text: users(:member).name
    end

    def press_sign_out
      visit companies_path
      click_button "Sign out"
      assert_selector "h1", text: "Sign in"
    end

    def start_watching = page.execute_script("sessionStorage.watching = 1")

    def times_seen = page.evaluate_script("Number(sessionStorage.seen || 0)")

    def sign_out_elsewhere = Session.last.destroy

    def expire = Session.update_all(updated_at: (Session::LIFETIME + 1.day).ago)

    def deactivate = users(:member).update_columns(deactivated_at: Time.current)

    def in_another_tab(&)
      window = open_new_window
      within_window(window) do
        visit tasks_path
        instance_eval(&)
      end
      window.close
    end

    def sign_in_here(user)
      fill_in "Email address", with: user.email_address
      fill_in "Password", with: "password123"
      a_moment_later
      click_button "Sign in"
      assert_selector ".sidebar__member", text: user.name
    end

    def come_back = page.execute_script("window.dispatchEvent(new Event('focus'))")

    def answer_the_check_with(answer)
      page.execute_script(<<~JS)
        const send = window.sent = window.fetch
        window.fetch = (input, options) => {
          if (!String(input.url || input).includes("/session/check")) return send(input, options)
          document.body.dataset.checked = true
          return #{answer}
        }
      JS
    end

    def active_element = browser.switch_to.active_element

    # Enter on another button, and the note is there at once.
    def leave_a_press_before_the_note
      load_in_full contact_path(@contact)
      assert_no_selector "html.just-answered"
      answer_the_check_with "Promise.reject(new TypeError())"
      page.execute_script(<<~JS)
        const button = Object.assign(document.createElement("button"), { type: "button" })
        button.style.cssText = "position: fixed; inset: 0; z-index: 99"
        document.body.append(button)
        button.focus()
        // However slow the machine, the presses come a tenth of a second apart.
        let at = performance.now() + 1000
        Object.defineProperty(Event.prototype, "timeStamp", { configurable: true, get: () => at })
        for (const type of [ "pointerdown", "keydown" ]) window.addEventListener(type, () => at += 100, true)
        button.addEventListener("click", () => {
          localStorage.removeItem("rapport:signed-in")
          window.dispatchEvent(new Event("focus"))
        })
      JS
      key "Enter"
      assert_on_button
    end

    def count_note_presses
      page.execute_script(<<~JS)
        window.notePresses = 0
        window.addEventListener("click", (event) => {
          event.stopImmediatePropagation()
          if (event.target.closest(".put-away-note button")) window.notePresses += 1
        }, true)
      JS
    end

    def key(code) = hold(code, times: 0)

    def hold(code, times: 5, began_before: false)
      name, text, number = code == "Enter" ? [ "Enter", "\r", 13 ] : [ " ", " ", 32 ]
      send = ->(type, **more) { browser.execute_cdp("Input.dispatchKeyEvent", type: type, code: code, key: name, windowsVirtualKeyCode: number, **more) }
      send.call("keyDown", text: text) unless began_before
      times.times { send.call("keyDown", text: text, autoRepeat: true) }
      send.call("keyUp")
    end

    def press_note(kind)
      x, y = page.evaluate_script("(({ x, y, width, height }) => [ x + width / 2, y + height / 2 ])(document.querySelector('.put-away-note button').getBoundingClientRect())")
      if kind == :touch
        browser.execute_cdp("Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ { x: x, y: y } ])
        browser.execute_cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])
      else
        %w[ mousePressed mouseReleased ].each { |type| browser.execute_cdp("Input.dispatchMouseEvent", type: type, x: x, y: y, button: "left", clickCount: 1) }
      end
    end

    def assert_on_button
      page.document.synchronize { raise Capybara::ElementNotFound, "The note's button has no focus" unless page.evaluate_script("!!document.activeElement.closest('.put-away-note button')") }
    end

    # As somebody who uses the keyboard does, and then the mouse, at the window's edge.
    def move_about
      keys = page.driver.browser.action
      keys.send_keys(:tab).perform
      assert_on_button
      keys.key_down(:shift).send_keys(:tab).key_up(:shift).perform
      assert_on_button
      5.times { keys.send_keys(:tab).perform }
      assert_on_button
      keys.move_to_location(5, 5).click.perform
      assert_on_button
    end

    def nobody_can_say
      answer_the_check_with "Promise.reject(new TypeError())"
      assert_no_selector "html.just-answered"
      hide_and_come_back
    end

    # The tabs' shared value went meanwhile, so the page is hidden before it asks.
    def hide_and_come_back
      page.execute_script("localStorage.removeItem('rapport:signed-in')")
      come_back
    end

    def open_search
      load_in_full contact_path(@contact)
      assert_no_selector "html.just-answered" # In which Space types nothing in the search.
      find("body").send_keys("/")
      assert_selector ".search-dialog[open]"
    end

    def open_shortcuts
      load_in_full contact_path(@contact)
      find("body").send_keys("?")
      assert_selector ".shortcuts-dialog[open]"
    end

    def open_lost
      load_in_full deal_board_path
      drag_card ".deal[data-deal-id='301']", "[data-outcome='lost']"
      assert_selector ".board-dialog[open]"
    end

    def open_question
      load_in_full contact_path(@contact)
      page.execute_script(<<~JS)
        const form = Object.assign(document.createElement("form"), { method: "post" })
        form.dataset.turboConfirm = "Really?"
        document.body.append(form)
        form.requestSubmit()
      JS
      assert_selector ".confirm-dialog[open]"
    end

    def open_popover
      load_in_full users_path
      a_moment_later
      click_button "Reset password", match: :first
      assert_selector ":popover-open"
      find(":popover-open input[type=password]", match: :first).click
    end

    def open_question_in_popover
      open_popover
      all(":popover-open input[type=password]").each { |field| field.set(TYPED) }
      a_moment_later
      click_button "Save password"
      assert_selector ":popover-open .confirm-dialog[open]"
    end

    def open_templates
      load_in_full contact_path(@contact)
      a_moment_later
      find(".composer__templates summary").click
      assert_selector ".composer__templates[open]"
    end

    def open_drawer
      size = page.current_window.size
      @undo << -> { page.current_window.resize_to(*size) }
      page.current_window.resize_to 420, 800
      load_in_full contact_path(@contact)
      a_moment_later
      find("[aria-label='Open navigation']").click
      assert_selector ".sidebar.is-open"
    end

    # What a screen reader is given.
    def spoken
      browser.execute_cdp("Accessibility.getFullAXTree")["nodes"].reject { |node| node["ignored"] }
        .filter_map { |node| node.dig("name", "value") }.join(" ")
    end

    def with_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      @undo << -> { ActionController::Base.allow_forgery_protection = false }
    end
end
