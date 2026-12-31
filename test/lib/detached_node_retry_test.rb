require "test_helper"
require "capybara"
require "selenium-webdriver"
require_relative "../support/detached_node_retry"

class DetachedNodeRetryTest < ActiveSupport::TestCase
  DETACHED = 'unknown error: unhandled inspector error: {"code":-32000,"message":"Node with given id does not belong to the document"}'

  { visible?: :element_displayed?, text: :element_text }.each do |reader, command|
    test "#{reader} retries a detached node" do
      page = page_with_error(command)
      element = page.find("div", visible: :all)
      assert_equal reader == :text ? "Hello" : true, element.public_send(reader)
      assert_equal 2, @calls
    end

    %i[find assert_selector].each do |query|
      test "#{query} retries a detached node while checking #{reader}" do
        page = page_with_error(command)
        filters = reader == :text ? { text: "Hello" } : { visible: true }
        assert page.public_send(query, "div", **filters)
        assert_equal 2, @calls
      end
    end
  end

  test "another unknown error reaches the caller on the first attempt" do
    page = page_with_error(:element_text, "unknown error: another inspector error")
    assert_raises(Selenium::WebDriver::Error::UnknownError) { page.find("div").text }
    assert_equal 1, @calls
  end

  private
    # Use Capybara's own queries and Selenium's response parser without starting Chrome.
    def page_with_error(command, message = DETACHED)
      page = Capybara::Session.new(:selenium)
      bridge = Object.new
      @calls = 0
      answer = lambda do
        @calls += 1
        if @calls == 1
          Selenium::WebDriver::Remote::Response.new(500, "value" => { "error" => "unknown error", "message" => message })
        end
        command == :element_text ? "Hello" : true
      end
      bridge.define_singleton_method(:element_displayed?) { |_| true } if command == :element_text
      bridge.define_singleton_method(command) { |_| answer.call }
      native = Selenium::WebDriver::Element.new(bridge, "node")
      node = Capybara::Selenium::Node.new(page.driver, native)
      page.driver.define_singleton_method(:find_css) { |*| [ node ] }
      page
    end
end
