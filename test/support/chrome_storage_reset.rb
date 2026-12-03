# Capybara 3.40 clears storage between tests with the CDP call
# Storage.clearDataForOrigin(origin: "*"), which recent Chrome rejects as an
# invalid URL. Fall back to clearing cookies, which is what a test needs.
require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"

module ChromeStorageReset
  private
    def execute_cdp(cmd, params = {})
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
      super("Network.clearBrowserCookies")
    end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageReset)
