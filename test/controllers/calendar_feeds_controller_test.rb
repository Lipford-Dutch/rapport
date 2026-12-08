require "test_helper"

class CalendarFeedsControllerTest < ActionDispatch::IntegrationTest
  test "serves the member's open tasks as all-day events without a session" do
    tasks(:send_quote).update!(title: "Quote; rush, today")
    get calendar_feed_path(token: users(:member).calendar_token)

    assert_response :success
    assert_equal "text/calendar; charset=utf-8", response.media_type + "; charset=" + response.charset
    body = response.body
    assert body.start_with?("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n")
    assert body.end_with?("END:VCALENDAR\r\n")
    assert_includes body, "UID:rapport-task-402@rapport"
    assert_includes body, "DTSTART;VALUE=DATE:20260210"
    assert_includes body, "DTEND;VALUE=DATE:20260211"
    assert_includes body, 'SUMMARY:Quote\; rush\, today (Maya Patel)'
    assert_not_includes body, "rapport-task-401" # the owner's task
    assert_equal "private, no-store", response.headers["Cache-Control"]
    body.split("\r\n").each { |line| assert_operator line.bytesize, :<=, 75 }
  end

  test "completed tasks leave the feed" do
    tasks(:send_quote).complete!
    get calendar_feed_path(token: users(:member).calendar_token)
    assert_not_includes response.body, "rapport-task-402"
  end

  test "calendar apps that look like old browsers still get the feed" do
    get calendar_feed_path(token: users(:member).calendar_token),
        headers: { "User-Agent" => "Mozilla/5.0 (Windows NT 6.1; Trident/7.0; rv:11.0) like Gecko" }
    assert_response :success
  end

  test "an unknown token or a deactivated member's gets a 404" do
    get calendar_feed_path(token: "nope")
    assert_response :not_found
    get calendar_feed_path(token: users(:deactivated_member).calendar_token)
    assert_response :not_found
  end
end
