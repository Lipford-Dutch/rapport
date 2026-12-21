require "test_helper"

class TaskCalendarTest < ActiveSupport::TestCase
  test "folds long lines at 75 octets without splitting characters" do
    task = Task.new(id: 9, title: "Résumé " * 30, due_on: Date.new(2026, 12, 9), updated_at: Time.utc(2026, 12, 8, 12))
    ics = TaskCalendar.new(users(:member), [ task ]).to_ics
    lines = ics.split("\r\n")
    assert lines.all? { |line| line.bytesize <= 75 }
    unfolded = ics.gsub("\r\n ", "")
    assert_includes unfolded, "SUMMARY:#{'Résumé ' * 29}Résumé"
    assert_includes ics, "DTSTAMP:20261208T120000Z"
  end

  test "new users get a calendar token and can rotate it" do
    user = User.create!(name: "Casey", email_address: "casey@example.com", password: "password123")
    token = user.calendar_token
    assert_operator token.length, :>=, 32
    user.rotate_calendar_token!
    assert_not_equal token, user.calendar_token
  end

  test "timed tasks emit a timed event in the workspace time zone and include notes in DESCRIPTION" do
    zone = ActiveSupport::TimeZone["America/New_York"]
    timed = Task.new(
      id: 21, title: "Call client", due_on: Date.new(2026, 12, 9), due_time: "14:30",
      notes: "Confirm delivery window.\nMention discount.", updated_at: Time.utc(2026, 12, 8, 12)
    )
    all_day = Task.new(
      id: 22, title: "Send brochure", due_on: Date.new(2026, 12, 10),
      updated_at: Time.utc(2026, 12, 8, 12)
    )

    ics = TaskCalendar.new(users(:member), [ timed, all_day ], time_zone: zone).to_ics
    unfolded = ics.gsub("\r\n ", "")

    assert_includes unfolded, "X-WR-TIMEZONE:America/New_York"
    assert_includes unfolded, "DTSTART;TZID=America/New_York:20261209T143000"
    assert_includes unfolded, "DTEND;TZID=America/New_York:20261209T150000"
    assert_includes unfolded, "DESCRIPTION:Confirm delivery window.\\nMention discount."
    assert_includes unfolded, "DTSTART;VALUE=DATE:20261210"
    assert_includes unfolded, "DTEND;VALUE=DATE:20261211"
  end
end
