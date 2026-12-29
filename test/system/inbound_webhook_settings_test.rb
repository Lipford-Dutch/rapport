require "application_system_test_case"

class InboundWebhookSettingsSystemTest < ApplicationSystemTestCase
  def sign_in
    visit new_session_path
    fill_in "Email", with: "owner@example.com"
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector ".sidebar"
  end

  test "a long inbound endpoint fits the table on a laptop and a phone" do
    hook = InboundWebhook.create!(name: "Contact page", last_received_at: Time.current)
    sign_in
    visit inbound_webhooks_path
    table = find(".table-wrap", text: inbound_hook_path(token: hook.token))
    [ 1280, 1024, 980, 768, 390 ].each do |width|
      page.driver.browser.manage.window.resize_to(width, 900)
      assert table.evaluate_script("this.scrollWidth <= this.clientWidth"), "table scrolls at #{width}px"
    end
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  test "owner chooses what a lead may change and copies the website form" do
    sign_in
    visit inbound_webhooks_path

    fill_in "Name", with: "Contact page"
    select "Leave the contact as it is", from: "When the contact already exists"
    click_button "Create inbound webhook"
    assert_selector ".token-reveal", text: "Inbound endpoint created: Contact page"
    hook = InboundWebhook.find_by!(name: "Contact page")
    assert_equal "never", hook.on_existing_contact

    within "##{ActionView::RecordIdentifier.dom_id(hook, :settings)}" do
      find("summary").click
      assert_text "A form for your website"
      assert_selector "pre", text: %(name="message")
      select "Fill blank fields only", from: "When the contact already exists"
      click_button "Save settings"
    end
    assert_text "Updated inbound webhook \"Contact page\"."
    assert_equal "blanks", hook.reload.on_existing_contact
  end

  test "owner switches automatic deals on and off on an existing webhook" do
    hook = InboundWebhook.create!(name: "Contact page", default_owner: users(:owner))
    settings = "##{ActionView::RecordIdentifier.dom_id(hook, :settings)}"
    row = "##{ActionView::RecordIdentifier.dom_id(hook)} [data-label='Automatic deals']"
    sign_in
    visit inbound_webhooks_path
    assert_selector row, text: "Off"

    find("#{settings} summary").click
    within settings do
      assert_unchecked_field "Also create a deal for each lead"
      check "Also create a deal for each lead"
      select "Long pipeline", from: "Default pipeline (for deals)"
      click_button "Save settings"
    end
    assert_selector row, text: "On"
    assert_equal pipelines(:long), post_lead(hook, "ada@example.com").deals.sole.pipeline

    find("#{settings} summary").click
    within settings do
      assert_select "Default pipeline (for deals)", selected: "Long pipeline"
      uncheck "Also create a deal for each lead"
      click_button "Save settings"
    end
    assert_selector row, text: "Off"
    assert_empty post_lead(hook, "grace@example.com").deals
  end

  # Sends a lead from outside the browser; returns its contact.
  def post_lead(hook, email)
    server = Capybara.current_session.server
    reply = Net::HTTP.post(URI("http://#{server.host}:#{server.port}#{inbound_hook_path(token: hook.token)}"),
      { email: email, message: "Hello" }.to_json, "Content-Type" => "application/json")
    assert_equal "201", reply.code
    Contact.find_by!(email: email)
  end

  test "a paused outbound webhook says how many deliveries are waiting" do
    webhook = Webhook.create!(name: "Paused sync", url: "https://hooks.example.com/sync", event_types: [ "*" ], active: false)
    DomainEvent.emit!(event_type: "contact.updated", subject_type: "Contact", subject_id: contacts(:jordan).id, actor: nil)

    sign_in
    visit webhooks_path
    within("tr", text: "Paused sync") { assert_text "1 waiting" }

    click_link "Paused sync"
    assert_text "1 delivery is waiting."
    assert_text "Waiting"
    assert_equal 1, webhook.held_count
  end
end
