require "application_system_test_case"

class InboundWebhookSettingsSystemTest < ApplicationSystemTestCase
  def sign_in
    visit new_session_path
    fill_in "Email", with: "owner@example.com"
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector ".sidebar"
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
