require "test_helper"

# Editing, deleting and pinning entries already on a timeline, and the
# company page's rolled-up timeline.
class ActivityEditingTest < ActionDispatch::IntegrationTest
  test "the author edits their own entry and the subject's last activity follows" do
    sign_in_as(users(:owner))
    activity = activities(:intro_call)

    get edit_activity_path(activity)
    assert_response :success
    assert_select "turbo-frame#body_activity_501 form textarea[name='activity[body]']"

    travel_to Time.zone.parse("2026-02-01 10:00") do
      patch activity_path(activity), params: { activity: { kind: "meeting", body: "Met in person instead" }, return_to: "/contacts/201?x=1" }
    end
    assert_redirected_to "/contacts/201?x=1"
    activity.reload
    assert_equal "meeting", activity.kind
    assert_equal "Met in person instead", activity.body
  end

  test "return_to never leaves the app" do
    sign_in_as(users(:owner))
    patch activity_path(activities(:intro_call)), params: { activity: { body: "Edited" }, return_to: "https://evil.example/phish" }
    assert_redirected_to "/phish"
    patch activity_path(activities(:intro_call)), params: { activity: { body: "Edited" }, return_to: "//evil.example/x" }
    assert_redirected_to "/x"
    patch activity_path(activities(:intro_call)), params: { activity: { body: "Edited" }, return_to: "javascript:alert(1)" }
    assert_redirected_to contact_path(contacts(:jordan))
  end

  test "a blank body re-renders the edit form" do
    sign_in_as(users(:owner))
    patch activity_path(activities(:intro_call)), params: { activity: { body: " " } }
    assert_response :unprocessable_entity
    assert_select "[role=alert]", text: /Body can't be blank/
  end

  test "another member cannot edit or delete an entry; an owner can delete it" do
    sign_in_as(users(:member))
    activity = activities(:intro_call) # written by the owner

    get edit_activity_path(activity)
    assert_redirected_to contact_path(contacts(:jordan))
    patch activity_path(activity), params: { activity: { body: "Hijacked" } }
    assert_equal "Intro call; wants pricing for the renewal.", activity.reload.body
    assert_no_difference -> { Activity.count } do
      delete activity_path(activity)
    end
    assert_match "Only the member who wrote this entry", flash[:alert]

    sign_in_as(users(:owner))
    member_entry = activities(:agent_note) # written by the member
    assert_difference -> { Activity.count }, -1 do
      delete activity_path(member_entry)
    end
    assert_redirected_to deal_path(deals(:renewal))
  end

  test "system entries cannot be edited, deleted or pinned" do
    sign_in_as(users(:member))
    system = activities(:won_entry)

    patch activity_path(system), params: { activity: { body: "Rewritten" } }
    assert_equal "Marked as won", system.reload.body
    assert_no_difference -> { Activity.count } do
      delete activity_path(system)
    end
    patch pin_activity_path(system)
    assert_nil system.reload.pinned_at
    assert_match "written by rapport", flash[:alert]
  end

  test "deleting the newest entry moves last_activity_at back to the one before" do
    sign_in_as(users(:owner))
    contact = contacts(:jordan)
    newer = contact.activities.create!(kind: "note", body: "Newer", user: users(:owner), occurred_at: Time.zone.parse("2026-03-01 09:00"))
    assert_equal newer.occurred_at, contact.reload.last_activity_at

    delete activity_path(newer)
    assert_equal activities(:intro_call).occurred_at, contact.reload.last_activity_at
  end

  test "pinning shows the entry in the Pinned list, at most three per record" do
    sign_in_as(users(:member))
    contact = contacts(:jordan)
    patch pin_activity_path(activities(:intro_call))
    assert_redirected_to contact_path(contact)

    get contact_path(contact)
    assert_select ".pinned #pinned_activity_501", text: /Intro call/
    assert_select "#activity_501.activity--pinned"

    extra = 3.times.map { |i| contact.activities.create!(kind: "note", body: "Extra #{i}", user: users(:member)) }
    patch pin_activity_path(extra[0])
    patch pin_activity_path(extra[1])
    patch pin_activity_path(extra[2])
    assert_nil extra[2].reload.pinned_at
    assert_match "Only 3 entries can be pinned", flash[:alert]

    patch unpin_activity_path(activities(:intro_call))
    assert_nil activities(:intro_call).reload.pinned_at
    patch pin_activity_path(extra[2])
    assert extra[2].reload.pinned?
  end

  test "pinned entries show on deal and company pages" do
    sign_in_as(users(:member))
    activities(:agent_note).pin!
    company_note = companies(:northstar).activities.create!(kind: "note", body: "Gate code 4411", user: users(:member))
    company_note.pin!

    get deal_path(deals(:renewal))
    assert_select ".pinned #pinned_activity_502"
    get company_path(companies(:northstar))
    assert_select ".pinned #pinned_activity_#{company_note.id}", text: /Gate code/
  end

  test "the company timeline rolls up its contacts' and deals' entries by default" do
    sign_in_as(users(:member))
    company = companies(:northstar)
    own = company.activities.create!(kind: "call", body: "Called the front desk", user: users(:member))

    get company_path(company)
    assert_select "#timeline_company_101 #activity_#{own.id}"
    assert_select "#timeline_company_101 #activity_501 .activity__source a[href='#{contact_path(contacts(:jordan))}']", text: "Jordan Ellis"
    assert_select "#timeline_company_101 #activity_502 .activity__source a[href='#{deal_path(deals(:renewal))}']", text: "Northstar renewal"
    assert_select "#activity_#{own.id} .activity__source", count: 0
    assert_select ".activity-scope a[aria-current=page]", text: "Include related"
    assert_select "#activity_503", count: 0 # another company's deal

    get company_path(company, scope: "direct")
    assert_select "#timeline_company_101 #activity_#{own.id}"
    assert_select "#activity_501", count: 0
    assert_select "#activity_502", count: 0
    assert_select ".activity-scope a[aria-current=page]", text: "This company only"
  end
end
