require "test_helper"

class TimelinePaginationTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
  end

  test "contact show renders only the first page of activities and loads older ones via Turbo Stream" do
    contact = contacts(:maya)
    base_time = Time.utc(2026, 6, 1, 12, 0, 0)
    32.times do |i|
      contact.activities.create!(
        kind: "note",
        body: "Timeline item #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.minutes
      )
    end

    get contact_path(contact)
    assert_response :success
    assert_select "#timeline_contact_#{contact.id} li.activity", count: Activity::TIMELINE_PAGE_SIZE
    assert_select "#timeline_more_contact_#{contact.id} a", text: "Load older activity"
    assert_includes response.body, "Timeline item 1"
    assert_not_includes response.body, "Timeline item 32"

    more_href = css_select("#timeline_more_contact_#{contact.id} a").first["href"]
    get more_href, as: :turbo_stream
    assert_response :success
    assert_equal Mime[:turbo_stream], response.media_type
    assert_select "turbo-stream[action='append'][target='timeline_contact_#{contact.id}'] template li.activity", count: 7
    assert_includes response.body, "Timeline item 32"
    assert_select "turbo-stream[action='replace'][target='timeline_more_contact_#{contact.id}'] a", count: 0
  end

  test "company rolled-up and direct timelines paginate cleanly" do
    company = companies(:northstar)
    base_time = Time.utc(2026, 6, 2, 12, 0, 0)
    26.times do |i|
      contacts(:jordan).activities.create!(
        kind: "call",
        body: "Contact call #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.minutes
      )
    end

    get company_path(company)
    assert_response :success
    assert_select "#timeline_company_#{company.id} li.activity", count: Activity::TIMELINE_PAGE_SIZE
    more_href = css_select("#timeline_more_company_#{company.id} a").first["href"]
    assert_includes more_href, "scope=all"

    get more_href, as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action='append'][target='timeline_company_#{company.id}'] template li.activity"

    get company_path(company, scope: "direct")
    assert_response :success
    assert_select "#timeline_more_company_#{company.id} a", count: 0
  end

  test "deal timeline paginates and HTML fallback renders older entries" do
    deal = deals(:renewal)
    base_time = Time.utc(2026, 6, 3, 12, 0, 0)
    27.times do |i|
      deal.activities.create!(
        kind: "note",
        body: "Deal note #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.minutes
      )
    end

    get deal_path(deal)
    assert_response :success
    assert_select "#timeline_deal_#{deal.id} li.activity", count: Activity::TIMELINE_PAGE_SIZE
    more_href = css_select("#timeline_more_deal_#{deal.id} a").first["href"]

    get more_href
    assert_response :success
    assert_select "#timeline_deal_#{deal.id} li.activity", count: 3
    assert_select "a[href='#{deal_path(deal)}']"
  end

  test "backdating an activity redraws only the first page and preserves Load older activity" do
    contact = contacts(:maya)
    base_time = Time.utc(2026, 6, 4, 12, 0, 0)
    26.times do |i|
      contact.activities.create!(
        kind: "note",
        body: "Existing #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.hours
      )
    end

    post contact_activities_path(contact),
      params: { activity: { kind: "call", body: "Backdated call", occurred_at: "2026-06-04T10:30" } },
      as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action='update'][target='timeline_contact_#{contact.id}'] template li.activity", count: Activity::TIMELINE_PAGE_SIZE
    assert_select "turbo-stream[action='replace'][target='timeline_more_contact_#{contact.id}'] a", text: "Load older activity"
    assert_select "turbo-stream[action='update'][target='timeline_notice_contact_#{contact.id}'] .flash", count: 0
  end

  test "backdating an activity older than page 1 shows a clear notice that it was saved further down" do
    contact = contacts(:maya)
    base_time = Time.utc(2026, 6, 4, 12, 0, 0)
    26.times do |i|
      contact.activities.create!(
        kind: "note",
        body: "Recent #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.hours
      )
    end

    post contact_activities_path(contact),
      params: { activity: { kind: "call", body: "Way older call", occurred_at: "2025-01-15T09:15" } },
      as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action='update'][target='timeline_contact_#{contact.id}'] template li.activity", count: Activity::TIMELINE_PAGE_SIZE
    assert_select "turbo-stream[action='update'][target='timeline_notice_contact_#{contact.id}'] .flash", text: /Logged on .*further down the timeline/
  end
end
