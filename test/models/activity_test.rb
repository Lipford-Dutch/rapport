require "test_helper"

class ActivityTest < ActiveSupport::TestCase
  test "requires a known kind, a body and a subject" do
    activity = Activity.new(kind: "fax", body: " ")
    assert_not activity.valid?
    %i[kind body subject].each { |attr| assert activity.errors.key?(attr), "expected an error on #{attr}" }
  end

  test "occurred_at defaults to now" do
    freeze_time do
      activity = contacts(:jordan).activities.create!(kind: "meeting", body: "Site visit", user: users(:owner))
      assert_equal Time.current, activity.occurred_at
    end
  end

  test "subjects are contacts, companies and deals" do
    assert companies(:harbor).activities.create(kind: "note", body: "Hi", user: users(:owner)).persisted?
    assert deals(:renewal).activities.create(kind: "call", body: "Hi", user: users(:owner)).persisted?
    activity = Activity.new(kind: "note", body: "Hi", subject: users(:owner))
    assert_not activity.valid?
  end

  test "author_label shows the agent and the member" do
    assert_equal "Agent · Sam Chen", activities(:agent_note).author_label
    assert_equal "Alex Rivera", activities(:intro_call).author_label
  end

  test "a record's timeline is newest first" do
    deal = deals(:renewal)
    newer = deal.activities.create!(kind: "note", body: "Later", user: users(:owner), occurred_at: Time.utc(2026, 2, 1))
    assert_equal [ newer.id, 502 ], deal.timeline.map(&:id)
  end

  test "a system entry cannot be changed, an ordinary entry can" do
    deal = deals(:renewal)
    deal.move_to!((deal.pipeline.stages.to_a - [ deal.stage ]).first, by: users(:owner))
    entry = deal.activities.where(system_entry: true).last

    assert_not entry.update(body: "Rewritten")
    assert_includes entry.errors.full_messages, "This entry was written by rapport and cannot be changed"
    assert_no_match(/Rewritten/, entry.reload.body)
    assert_not entry.update(occurred_at: 1.year.ago)

    note = deal.activities.create!(kind: "note", body: "Called", user: users(:owner))
    assert note.update(body: "Called twice")
  end

  test "timeline_page walks all entries in newest-first order with timestamp ties and no duplicates" do
    contact = contacts(:maya)
    tied_time = Time.utc(2026, 3, 1, 12, 0, 0)
    created = 7.times.map do |i|
      occurred_at = i < 3 ? tied_time : tied_time - i.minutes
      contact.activities.create!(kind: "note", body: "Entry #{i}", user: users(:owner), occurred_at: occurred_at)
    end

    expected_ids = contact.timeline.pluck(:id)
    assert_equal 7, expected_ids.size

    seen = []
    cursor = nil
    pages = 0
    loop do
      page = Activity.timeline_page(contact.timeline, before: cursor, limit: 3)
      seen.concat(page.records.map(&:id))
      pages += 1
      cursor = page.next_cursor
      break if cursor.nil?
    end

    assert_equal 3, pages
    assert_equal expected_ids, seen
    assert_equal created.size, seen.uniq.size
  end

  test "timeline_page ignores malformed cursors and paginates company rolled-up timelines" do
    company = companies(:northstar)
    first_page = Activity.timeline_page(company.rolled_up_timeline, before: "not-a-cursor", limit: 1)
    assert_equal 1, first_page.records.size
    assert first_page.next_cursor.present?

    second_page = Activity.timeline_page(company.rolled_up_timeline, before: first_page.next_cursor, limit: 10)
    assert_empty first_page.records.map(&:id) & second_page.records.map(&:id)
    assert_equal company.rolled_up_timeline.map(&:id), (first_page.records + second_page.records).map(&:id)
  end
end
