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
end
