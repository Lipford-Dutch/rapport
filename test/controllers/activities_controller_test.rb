require "test_helper"

class ActivitiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "logging on a contact, company or deal prepends to its timeline by Turbo Stream" do
    { contact_activities_path(contacts(:jordan)) => "timeline_contact_201",
      company_activities_path(companies(:harbor)) => "timeline_company_102",
      deal_activities_path(deals(:renewal)) => "timeline_deal_301" }.each do |path, target|
      assert_difference -> { Activity.count }, 1 do
        post path, params: { activity: { kind: "call", body: "Left a voicemail" } }, as: :turbo_stream
      end
      assert_response :success
      assert_select "turbo-stream[action='prepend'][target='#{target}'] template", text: /Left a voicemail/
      assert_select "turbo-stream[action='replace'] template form.composer"
    end
    activity = Activity.order(:id).last
    assert_equal users(:member), activity.user
    assert_equal "call", activity.kind
    assert_not activity.system_entry
  end

  test "a blank body re-renders the composer with the error" do
    assert_no_difference -> { Activity.count } do
      post deal_activities_path(deals(:renewal)), params: { activity: { kind: "note", body: " " } }, as: :turbo_stream
    end
    assert_response :unprocessable_entity
    assert_select "turbo-stream[action='replace'][target='composer_deal_301'] template", text: /Body can't be blank/
  end

  test "an unknown kind is refused and the HTML fallback redirects" do
    post contact_activities_path(contacts(:jordan)), params: { activity: { kind: "fax", body: "Hi" } }
    assert_redirected_to contact_path(contacts(:jordan))
    assert_match "Kind is not included", flash[:alert]

    post contact_activities_path(contacts(:jordan)), params: { activity: { kind: "note", body: "Hi" } }
    assert_redirected_to contact_path(contacts(:jordan))
  end

  test "contact and company pages show the composer and timeline" do
    get contact_path(contacts(:jordan))
    assert_select "form#composer_contact_201 input[type=radio][name='activity[kind]']", 4
    assert_select "#activity_501", text: /Intro call/

    get company_path(companies(:northstar), scope: "direct")
    assert_select "form#composer_company_101"
    assert_select "#timeline_empty_company_101", "No activity yet."
  end

  test "an entry logged for an earlier time lands in its place on the timeline" do
    deal = deals(:renewal)
    post deal_activities_path(deal), params: { activity: { kind: "call", body: "Earlier call", occurred_at: "2026-01-20T09:15" } }, as: :turbo_stream
    entry = deal.activities.find_by!(body: "Earlier call")
    assert_equal Time.utc(2026, 1, 20, 9, 15), entry.occurred_at
    assert_equal Time.utc(2026, 1, 21, 14, 2), deal.reload.last_activity_at
    assert_select "turbo-stream[action='update'][target='timeline_deal_301'] template li.activity" do |items|
      assert_operator items.index { |li| li["id"] == "activity_502" }, :<, items.index { |li| li["id"] == "activity_#{entry.id}" }
    end

    # With the zone a browser sends.
    post deal_activities_path(deal), params: { activity: { kind: "call", body: "Zoned", occurred_at: "2026-01-20T14:15:00.000Z" } }
    assert_equal Time.utc(2026, 1, 20, 14, 15), deal.activities.find_by!(body: "Zoned").occurred_at
  end

  test "a company's rolled-up timeline keeps its contacts' entries when one is backdated" do
    company = companies(:northstar)
    params = { activity: { kind: "note", body: "Old visit", occurred_at: "2026-01-01T09:00" } }
    post company_activities_path(company), params: params.merge(scope: "all"), as: :turbo_stream
    assert_select "turbo-stream[target='timeline_company_101'] #activity_501"
    assert_select "input[name=scope][value=all]"

    post company_activities_path(company), params: params.deep_merge(scope: "direct", activity: { occurred_at: "2025-01-01T09:00" }), as: :turbo_stream
    assert_select "turbo-stream[target='timeline_company_101'] #activity_501", 0
  end

  test "a time to come, or no time at all, is refused; blank is now" do
    deal = deals(:renewal)
    [ 1.day.from_now.iso8601, "2026-13-45T99:00", "soon" ].each do |bad|
      assert_no_difference("Activity.count", bad) do
        post deal_activities_path(deal), params: { activity: { kind: "note", body: "Kept", occurred_at: bad } }, as: :turbo_stream
      end
      assert_response :unprocessable_entity
      assert_select "textarea", /Kept/
    end
    freeze_time do
      post deal_activities_path(deal), params: { activity: { kind: "note", body: "Now", occurred_at: "" } }
      assert_equal Time.current, deal.activities.find_by!(body: "Now").occurred_at
    end
  end

  test "editing an entry can move when it happened, and leaving it alone keeps the seconds" do
    sign_in_as(users(:owner))
    entry = activities(:intro_call)
    entry.update_columns(occurred_at: Time.utc(2026, 1, 18, 9, 30, 42))
    patch activity_path(entry), params: { activity: { body: "Same time", occurred_at: "2026-01-18T09:30" } }
    assert_equal 42, entry.reload.occurred_at.sec
    patch activity_path(entry), params: { activity: { body: "Moved", occurred_at: "2026-01-17T08:00" } }
    assert_equal Time.utc(2026, 1, 17, 8), entry.reload.occurred_at
  end

  test "logging an activity with remind_on creates a follow-up task in the same submit" do
    contact = contacts(:jordan)
    assert_difference [ -> { contact.activities.count }, -> { contact.tasks.count } ], 1 do
      post contact_activities_path(contact), params: {
        activity: { kind: "call", body: "Discussed Q2 renewal options" },
        remind_on: "2026-03-15"
      }, as: :turbo_stream
    end
    assert_response :success
    task = contact.tasks.order(:id).last
    assert_equal Date.new(2026, 3, 15), task.due_on
    assert_equal users(:member), task.owner
    assert_includes task.title, "Discussed Q2 renewal options"
    assert_select "turbo-stream[action='replace'][target='tasks_contact_#{contact.id}']"

    assert_no_difference [ -> { contact.activities.count }, -> { contact.tasks.count } ] do
      post contact_activities_path(contact), params: {
        activity: { kind: "note", body: "Bad reminder" },
        remind_on: "not-a-date"
      }, as: :turbo_stream
    end
    assert_response :unprocessable_entity
    assert_select "[role=alert]", /Remind me is not a valid date/
  end
end
