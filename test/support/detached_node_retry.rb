# When Turbo swaps the page while chromedriver is still inspecting a node it
# just found, chromedriver answers "Node with given id does not belong to the
# document" as an unknown error, not as a stale element, so Capybara gave up at
# once instead of finding the node again (issue #129). Treated here as the stale
# element it is, so Capybara's usual wait and reload apply.
require "capybara/node/base"

module DetachedNodeRetry
  DETACHED = "Node with given id does not belong to the document"

  protected
    def catch_error?(error, errors = nil)
      super || (errors.nil? && DetachedNodeRetry.detached?(error))
    end

  def self.detached?(error)
    error.is_a?(Selenium::WebDriver::Error::UnknownError) && error.message.include?(DETACHED)
  end
end

Capybara::Node::Base.prepend(DetachedNodeRetry)
