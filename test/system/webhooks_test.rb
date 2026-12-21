require "application_system_test_case"

class WebhooksSystemTest < ApplicationSystemTestCase
  test "owner creates outbound webhook, sends ping, replays delivery, and creates inbound webhook with zero CSP violations" do
    visit new_session_path
    fill_in "Email", with: "owner@example.com"
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector ".sidebar"

    within ".sidebar" do
      click_link "Settings"
    end
    click_link "Webhooks"
    assert_selector "h1", text: "Webhooks"

    fill_in "Name", with: "System Hook"
    fill_in "Endpoint URL", with: "https://hooks.example.com/system"
    fill_in "Event types", with: "deal.won"
    click_button "Create webhook"

    assert_selector ".token-reveal", text: "Signing secret for System Hook"
    assert_text "whsec_"

    click_link "System Hook"
    assert_selector "h1", text: "System Hook"

    click_button "Test ping"
    assert_text "webhook.ping"

    click_button "Replay"
    assert_text "Queued replay of webhook.ping"

    click_link "All webhooks"
    within("nav[aria-label='Webhook direction']") { click_link "Inbound" }
    assert_selector "h1", text: "Inbound webhooks"

    fill_in "Name", with: "Landing Page"
    fill_in "Default tags", with: "landing"
    check "Also create a deal for each lead"
    check "Require HMAC-SHA256 signature verification"
    click_button "Create inbound webhook"

    assert_selector ".token-reveal", text: "Inbound endpoint created: Landing Page"
    assert_text "/hooks/in/inb_"
    assert_text "whsec_"
  end
end
