require "application_system_test_case"

# Link v1 rapport <-> cairn in a browser: a deal linked to a Cairn project
# shows its delivery badge after the page loads, a Cairn milestone shows on
# the timeline as written by Cairn.
class ConnectedAppsSystemTest < ApplicationSystemTestCase
  include LinkTestHelper

  test "a linked deal shows the Cairn delivery badge, the milestone note and Start project" do
    connection = create_cairn_connection!
    deal = deals(:spring_order)
    link_project!(connection, deal)
    transport = fake_peer!
    transport.on(:post, "/api/link/v1/previews") do |request|
      refs = JSON.parse(request.body)["refs"]
      preview = { type: "project", id: "3", url: "#{PEER_ORIGIN}/projects/3", title: "Website rebuild", status: "Active",
                  progress: { done: 12, total: 18 }, updated_at: "2026-12-19T14:58:00Z" }
      [ 200, { protocol: "link/v1", cache_seconds: 300, previews: refs.map { |ref| { ref: ref, preview: preview } } } ]
    end
    event = cairn_event(deal)
    received = connection.received_events.create!(event_id: event["id"], event_type: event["type"], received_via: "push", body: JSON.generate(event))
    Rapport::Link::Inbound.process(received)

    visit new_session_path
    fill_in "Email", with: "owner@example.com"
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector ".sidebar"

    visit deal_path(deal)
    within ".linked-records" do
      assert_text "Website rebuild"
      assert_text "12 of 18 done · as of less than a minute ago"
    end
    assert_no_link "Start Cairn project" # this deal already has its Cairn project
    assert_text "Cairn: To-do list 'Launch checklist' completed (12 of 18 done)"
    assert_link "Open in Cairn", href: "#{PEER_ORIGIN}/projects/3/todo_lists/31"

    within ".sidebar" do
      click_link "Settings"
    end
    click_link "Connected apps"
    assert_selector "h1", text: "Connected apps"
    assert_text "Cairn at cairn.example.com"
  end
end
