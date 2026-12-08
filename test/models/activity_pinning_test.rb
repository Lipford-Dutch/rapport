require "test_helper"

class ActivityPinningTest < ActiveSupport::TestCase
  test "at most three pinned entries per record" do
    contact = contacts(:jordan)
    entries = 4.times.map { |i| contact.activities.create!(kind: "note", body: "Note #{i}", user: users(:owner)) }
    entries.first(3).each(&:pin!)
    assert_raises(ActiveRecord::RecordInvalid) { entries.last.pin! }
    assert_equal 3, contact.pinned_activities.count

    # Another record's pins do not count.
    deals(:renewal).activities.create!(kind: "note", body: "Deal note", user: users(:owner)).pin!
  end

  test "a system entry cannot be pinned" do
    assert_raises(ActiveRecord::RecordInvalid) { activities(:won_entry).pin! }
  end

  test "permissions: author edits; owners delete; nobody touches system entries" do
    note = activities(:agent_note) # written for the member
    assert note.editable_by?(users(:member))
    assert_not note.editable_by?(users(:owner))
    assert note.deletable_by?(users(:owner))
    assert_not activities(:intro_call).deletable_by?(users(:member))
    assert_not activities(:won_entry).deletable_by?(users(:member))
    assert_not activities(:won_entry).editable_by?(users(:member))
  end
end
