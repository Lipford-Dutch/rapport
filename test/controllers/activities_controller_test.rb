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
end
