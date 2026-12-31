require "test_helper"
require_relative "support/chrome_storage_reset"
require_relative "support/detached_node_retry"

# Capybara waits 2 seconds by default, which a busy machine or CI runner exceeds.
Capybara.default_max_wait_time = 10

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Keep headless Chrome system tests in one process once the count crosses
  # Rails's 50-test parallelization threshold (16 concurrent Chrome + Puma
  # workers contend on SQLite and the shared data folder).
  parallelize(workers: 1)

  if ENV.key?("RAPPORT_SYSTEM_SHARD")
    require_relative "support/system_test_shard"

    def self.runnable_methods
      SystemTestShard.select(name, super, ENV.fetch("RAPPORT_SYSTEM_SHARD"))
    end
  end

  # Headless Chrome. Selenium Manager finds Chrome and its driver on CI and on
  # most desktops. Where only Chromium is installed it is used with the
  # chromedriver beside it; CHROME_BIN and CHROMEDRIVER_BIN override both.
  def self.executable(*names)
    dirs = ENV["PATH"].to_s.split(File::PATH_SEPARATOR)
    names.product(dirs).map { |name, dir| File.join(dir, name) }.find { |path| File.executable?(path) }
  end

  chrome_bin = ENV["CHROME_BIN"].presence
  chrome_bin ||= executable("chromium", "chromium-browser") unless executable("google-chrome", "google-chrome-stable")
  driver_bin = ENV["CHROMEDRIVER_BIN"].presence || (executable("chromedriver") if chrome_bin)
  Selenium::WebDriver::Chrome::Service.driver_path = driver_bin if driver_bin

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 900 ] do |options|
    options.binary = chrome_bin if chrome_bin
    options.add_option("goog:loggingPrefs", { browser: "ALL" })
    # No password manager. After a sign-in with a fixture password Chrome asks a
    # breach service about it, and when the answer says "leaked" it opens a
    # tab-modal "Change your password" dialog that drops every click and key
    # sent to the page (issue #129). The answer arrives over the network at no
    # fixed time, so whether a test's next click came before it was luck.
    options.add_preference("credentials_enable_service", false)
    options.add_preference("profile.password_manager_enabled", false)
    options.add_preference("profile.password_manager_leak_detection", false)
  end

  # RAPPORT_SYSTEM_TEST_CPU_THROTTLE=6 runs the page N times slower, as on a
  # starved CI runner, to bring out a test that acts before the page is ready.
  CPU_THROTTLE = Integer(ENV.fetch("RAPPORT_SYSTEM_TEST_CPU_THROTTLE", 1))

  setup do
    page.driver.browser.execute_cdp("Emulation.setCPUThrottlingRate", rate: CPU_THROTTLE) if CPU_THROTTLE > 1
  end

  # No page a system test visits may trip the content security policy. Asked
  # before Capybara's own teardown, which leaves the page.
  def before_teardown
    refused = page.driver.browser.logs.get(:browser).map(&:message).grep(/content security policy/i)
    assert_empty refused, "the browser refused something under the content security policy"
  ensure
    clear_app_storage
    super
  end

  # Capybara's reset clears cookies only (support/chrome_storage_reset.rb), so
  # what a page kept in localStorage or sessionStorage (a folded sidebar group,
  # a theme) would reach the next test. Cleared here, while the page is still on
  # the app's origin; a page elsewhere or already gone is left alone.
  def clear_app_storage
    page.execute_script("try { window.localStorage.clear(); window.sessionStorage.clear() } catch (error) {}")
  rescue StandardError
    nil
  end

  # RAPPORT_SYSTEM_TEST_RETRIES=1 runs a failing browser test once more in a
  # fresh browser session before it counts, and says so. Off by default: the
  # races behind issue #129 are fixed, so a failure is a failure. Kept for a
  # maintainer chasing a new one.
  RETRIES = Integer(ENV.fetch("RAPPORT_SYSTEM_TEST_RETRIES", 0))

  def run
    result = super
    return result if @retrying || result.passed? || result.skipped?

    RETRIES.times do |attempt|
      warn "\n[system test retry #{attempt + 1}] #{self.class}##{name}: #{result.failures.first&.message.to_s.lines.first.to_s.strip}"
      Capybara.reset_sessions!
      again = self.class.new(name)
      again.instance_variable_set(:@retrying, true)
      result = again.run
      break if result.passed?
    end
    result
  end

  # Signs in through the form, as a member would, and waits for Today.
  def sign_in(user)
    visit new_session_path
    fill_in "Email address", with: user.email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  # A page opened within half a second of a press takes no press at first
  # (app/views/shared/_press_script.html.erb), and a select drops it unsaid.
  def visit(...)
    super
    assert_no_selector "html.just-answered"
  end

  # Waits until the page, its stylesheet and fonts have loaded, so a click
  # never lands on a control that is still moving into place.
  def visit_loaded(path)
    visit path
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const ready = () => document.fonts.ready.then(() => done(true))
      document.readyState === "complete" ? ready() : window.addEventListener("load", ready, { once: true })
    JS
  end

  # Sets the clock the page reads from its events: a press after this is no
  # second press of a double click (app/javascript/double_press.js), however
  # soon the test makes it. Lasts until the page is loaded anew.
  def a_moment_later
    page.execute_script(<<~JS)
      window.eventTime ||= Object.getOwnPropertyDescriptor(Event.prototype, "timeStamp").get
      window.eventsAhead = (window.eventsAhead || 0) + 1000
      Object.defineProperty(Event.prototype, "timeStamp", {
        configurable: true, get() { return window.eventTime.call(this) + window.eventsAhead }
      })
    JS
  end

  # Drags a board card onto a column or a drop zone, which shows a tick after
  # dragstart. Selenium's native drag is unreliable in headless Chrome, so
  # dispatch the same HTML5 drag events a browser fires; the board controller
  # handles them.
  def drag_card(card, target)
    page.execute_script(<<~JS, find(card))
      const [card] = arguments
      window.boardDrag = new DataTransfer()
      card.dispatchEvent(new DragEvent("dragstart", { bubbles: true, cancelable: true, dataTransfer: window.boardDrag }))
    JS
    assert_selector target, visible: true
    page.execute_script(<<~JS, find(card), find(target))
      const [card, target] = arguments
      const fire = (el, type) => el.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: window.boardDrag }))
      fire(target, "dragenter")
      fire(target, "dragover")
      fire(target, "drop")
      fire(card, "dragend")
    JS
  end

  # Opens a board card's menu and waits until it is beside its button. It opens
  # in the window's corner, so a click aimed too early lands on the sidebar.
  def open_card_menu(deal_name)
    find("button[aria-label=\"Move #{deal_name}\"]").click
    assert_selector ".deal-menu[data-placed]"
  end

  # Runs the block (a click that loads a page), then waits until the page it
  # left is gone. For an action that comes back to the same address showing the
  # same things: an assertion alone would pass on the old page, and the next
  # click would land on a node Turbo is about to replace.
  def expecting_new_page
    page.execute_script("document.body.dataset.leaving = ''")
    yield
    assert_no_selector "body[data-leaving]", visible: :all
  end

  # Runs the block (a click that asks first), checks the exact question and
  # presses the answer. The document is searched, so it works inside `within`.
  def answer_question(question, with:)
    yield
    dialog = page.document.find("dialog.confirm-dialog")
    assert_equal question, dialog.find(".confirm-dialog__question").text
    dialog.click_button with
    page.document.assert_no_selector "dialog.confirm-dialog"
    page.document.assert_no_selector "html.just-answered" # The page takes no press until then.
  end

  def say_yes(question, &) = answer_question(question, with: "OK", &)
  def say_no(question, &) = answer_question(question, with: "Cancel", &)

  # Opens a saved view from the list's Views menu.
  def open_saved_view(name)
    find(".view-switcher__menu > summary").click
    within(".view-switcher__menu") { click_link name }
  end

  # Picks an option from a searchable combobox field by label.
  def pick_option(text, from:, search: text)
    input = find_field(from)
    input.click
    input.fill_in with: search
    combobox = input.ancestor(".combobox")
    combobox.find(".combobox__option", text: text).click
  end
end
