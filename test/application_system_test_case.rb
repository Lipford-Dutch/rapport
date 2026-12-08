require "test_helper"
require_relative "support/chrome_storage_reset"

# Capybara waits 2 seconds by default, which a busy machine or CI runner exceeds.
Capybara.default_max_wait_time = 10

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Keep headless Chrome system tests in one process once the count crosses
  # Rails's 50-test parallelization threshold (16 concurrent Chrome + Puma
  # workers contend on SQLite and the shared data folder).
  parallelize(workers: 1)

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
  end

  # Opens a saved view from the list's Views menu.
  def open_saved_view(name)
    find(".view-switcher__menu > summary").click
    within(".view-switcher__menu") { click_link name }
  end
end
