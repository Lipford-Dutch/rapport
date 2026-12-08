require "test_helper"

# last_activity_at follows member-written activities only (docs/PACKS.md).
class LastActivityTest < ActiveSupport::TestCase
  test "logging a call, note, meeting or message moves last_activity_at without touching updated_at" do
    deal = deals(:pilot)
    assert_nil deal.last_activity_at
    updated = deal.updated_at

    at = Time.utc(2026, 2, 3, 10, 0)
    deal.activities.create!(kind: "call", body: "Left a message", user: users(:owner), occurred_at: at)
    deal.reload
    assert_equal at, deal.last_activity_at
    assert_equal updated, deal.updated_at

    older = Time.utc(2026, 2, 1, 9, 0)
    deal.activities.create!(kind: "note", body: "Backdated note", user: users(:owner), occurred_at: older)
    assert_equal at, deal.reload.last_activity_at, "an older entry does not move it back"
  end

  test "system entries and field edits do not count" do
    deal = deals(:renewal)
    before = deal.last_activity_at
    assert_not_nil before

    deal.update!(name: "Northstar renewal, year two")
    assert_equal before, deal.reload.last_activity_at

    deal.activities.create!(kind: "note", body: "Moved to Proposal", user: users(:owner), system_entry: true, occurred_at: Time.utc(2026, 3, 1))
    assert_equal before, deal.reload.last_activity_at
  end

  test "deleting or moving an activity recomputes both records" do
    contact = contacts(:jordan)
    other = contacts(:maya)
    late = contact.activities.create!(kind: "meeting", body: "Site visit", user: users(:owner), occurred_at: Time.utc(2026, 2, 10))
    assert_equal Time.utc(2026, 2, 10), contact.reload.last_activity_at

    late.update!(subject: other)
    assert_equal activities(:intro_call).occurred_at, contact.reload.last_activity_at
    assert_equal Time.utc(2026, 2, 10), other.reload.last_activity_at

    late.destroy!
    assert_nil other.reload.last_activity_at
  end

  test "works on an archived deal without running its validations" do
    deal = deals(:archived_deal)
    deal.activities.create!(kind: "message", body: "Texted", user: users(:owner), occurred_at: Time.utc(2026, 2, 5))
    assert_equal Time.utc(2026, 2, 5), deal.reload.last_activity_at
  end

  test "is a sort column on every record type" do
    assert_equal "last_activity_at", Contact.sort_column("last_activity_at")
    assert_equal "last_activity_at", Company.sort_column("last_activity_at")
    assert_equal "last_activity_at", Deal.sort_column("last_activity_at")
    assert_equal 301, Deal.where(pipeline_id: 1).sorted_by("last_activity_at", "desc").first.id
  end
end
