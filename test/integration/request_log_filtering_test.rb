require "test_helper"

# Secret tokens in a path segment never reach the request log (B23).
class RequestLogFilteringTest < ActionDispatch::IntegrationTest
  def filtered(path)
    ActionDispatch::Request.new(Rack::MockRequest.env_for(path)).filtered_path
  end

  test "the inbound hook and calendar feed tokens are masked" do
    assert_equal "/hooks/in/[FILTERED]", filtered("/hooks/in/inb_secret123")
    assert_equal "/calendar/[FILTERED].ics", filtered("/calendar/cal_secret456.ics")
    assert_equal "/calendar/[FILTERED].ics?x=1", filtered("/calendar/cal_secret456.ics?x=1")
    assert_equal "/contacts/12", filtered("/contacts/12")
  end

  test "a request to the inbound hook logs no token" do
    io = StringIO.new
    capture = ActiveSupport::Logger.new(io)
    Rails.logger.broadcast_to(capture)
    begin
      post inbound_hook_path(token: "inb_logged_secret"), params: "{}", headers: { "CONTENT_TYPE" => "application/json" }
    ensure
      Rails.logger.stop_broadcasting_to(capture)
    end
    assert_response :not_found
    assert_match %r{/hooks/in/\[FILTERED\]}, io.string
    assert_no_match(/inb_logged_secret/, io.string)
  end
end
