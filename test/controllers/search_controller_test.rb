require "test_helper"

class SearchControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    Rapport::Search.rebuild!
  end

  test "the full results page works without JavaScript and groups by type" do
    get search_path(q: "Northstar")
    assert_response :success
    assert_select "h1", "Search"
    assert_select "input[name=q][value=Northstar]"
    assert_equal %w[Contacts Companies Deals], css_select(".search-group__title").map(&:text)
    assert_select "a.search-result[href=?]", company_path(101)
    assert_select "a.search-result mark", text: /Northstar/i
  end

  test "an activity result links to its subject's timeline" do
    get search_path(q: "pricing")
    assert_select ".search-group__title", "Activities"
    assert_select "a.search-result[href=?]", contact_path(201, anchor: "activity_501"), text: /Call · Jordan Ellis/
  end

  test "archived results are marked" do
    get search_path(q: "Devon")
    assert_select "a.search-result", text: /Devon Brooks\s+Archived/
  end

  test "a frame request answers with the results frame only" do
    get search_path(q: "Maya"), headers: { "Turbo-Frame" => "search_results" }
    assert_response :success
    assert_select "turbo-frame#search_results a.search-result", text: /Maya Patel/
    assert_select "nav.nav-group", count: 0
    assert_select "a[href=?]", search_path(q: "Maya"), text: "See all results"
  end

  test "empty and hostile queries render" do
    get search_path
    assert_response :success
    assert_select ".search-results__empty", /Type to search/

    get search_path(q: 'a "quoted* NEAR -x')
    assert_response :success
    assert_select ".search-results__empty", /No results/
  end

  test "a digit-only query finds a formatted phone number on the page and in the frame" do
    contact = Contact.create!(first_name: "Dial", last_name: "Tone", phone: "+1 (555) 123-4567")

    get search_path(q: "5551234567")
    assert_response :success
    assert_select "a.search-result[href=?]", contact_path(contact), count: 1

    get search_path(q: "1234567"), headers: { "Turbo-Frame" => "search_results" }
    assert_select "turbo-frame#search_results a.search-result[href=?]", contact_path(contact), count: 1

    get search_path(q: "5550141")
    assert_select "a.search-result[href=?]", contact_path(201), count: 1
  end

  test "every page has the search trigger" do
    get contacts_path
    assert_select "a.sidebar__search[href=?]", search_path
    assert_select "dialog.search-dialog input#global-search"
  end

  test "task links work in the palette and full results" do
    get search_path(q: "kickoff"), headers: { "Turbo-Frame" => "search_results" }
    assert_select "turbo-frame a.search-result[href=?]", deal_path(302), text: /Harbor spring order · Due 2026-01-20 · Done/
    get search_path(q: "price list")
    assert_select "a.search-result[href=?]", today_path, text: /Update the price list/
  end
end
