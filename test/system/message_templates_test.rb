require "application_system_test_case"

class MessageTemplatesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  # Waits until the page, its stylesheet and fonts have loaded, so a click
  # never lands on a control that is still moving into place.
  def visit_loaded(path)
    visit path
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const ready = () => document.fonts.ready.then(() => done(true))
      document.readyState === "complete" ? ready() : window.addEventListener("load", ready, { once: true })
    JS
  end

  test "add, edit, archive and restore a template" do
    within("nav[aria-label=Resources]") { click_link "Templates" }
    assert_selector "h1", text: "Message templates"
    click_link "Add a template"
    assert_selector "h1", text: "New template"
    fill_in "Name", with: "Price follow-up"
    select "Email", from: "Kind"
    fill_in "Subject", with: "Your price from {{company.name}}"
    fill_in "Message", with: "Hi {{contact.first_name}}, any questions?"
    click_button "Save template"

    assert_text "Added the template Price follow-up."
    find(".template-row summary", text: "Price follow-up").click
    within(find(".template-row", text: "Price follow-up")) { click_link "Edit" }
    assert_selector "h1", text: "Edit Price follow-up"
    fill_in "Name", with: "Price check-in"
    click_button "Save template"
    assert_selector ".template-row__name", text: "Price check-in"

    find(".template-row summary", text: "Price check-in").click
    accept_confirm do
      within(find(".template-row", text: "Price check-in")) { click_button "Archive" }
    end
    assert_text "Archived the template Price check-in."
    assert_no_selector ".template-row__name", text: "Price check-in"

    click_link "Archived"
    find(".template-row summary", text: "Price check-in").click
    within(find(".template-row", text: "Price check-in")) { click_button "Restore" }
    assert_text "Restored the template Price check-in."
    click_link "Active"
    assert_selector ".template-row__name", text: "Price check-in"
  end

  test "search and the kind filter narrow the templates list" do
    MessageTemplate.create!(name: "Voicemail script", kind: "call", body: "Hi, returning your call about pricing.")
    visit templates_path
    assert_selector ".template-row", minimum: 3
    fill_in "Search templates", with: "voicemail"
    assert_selector ".template-row", count: 1
    assert_selector ".template-row__name", text: "Voicemail script"
    fill_in "Search templates", with: ""
    select "Call", from: "Kind"
    assert_selector ".template-row", count: 1
    select "Email", from: "Kind"
    assert_no_selector ".template-row__name", text: "Voicemail script"
    fill_in "Search templates", with: "nothing like this"
    assert_text "No templates match."
  end

  test "use a template from a deal, insert it and log it" do
    MessageTemplate.create!(name: "Stage note", kind: "email", subject: "About {{deal.name}}",
                            body: "Hi {{contact.first_name}}, {{deal.name}} is at {{deal.stage}}. {{user.name}}")
    deal = deals(:renewal)
    visit_loaded deal_path(deal)
    page.execute_script("window.pageMarker = 'kept'")

    find(".composer__templates > summary", text: "Use template").click
    assert_selector ".composer__templates[open]"
    within(".composer__templates") { click_link "Stage note" }

    preview = find(".template-preview")
    expected = "Hi Jordan, Northstar renewal is at #{deal.stage.name}. Alex Rivera"
    assert_equal expected, preview.find("pre[data-template-body]").text
    assert_equal "mailto:jordan@northstar.example?subject=About%20Northstar%20renewal&body=#{ERB::Util.url_encode(expected)}",
                 preview.find_link("Open in Mail")[:href]
    assert preview.find_link("Open in SMS")[:href].start_with?("sms:5550141?body=Hi%20Jordan")

    preview.click_button "Insert into composer"
    assert_no_selector ".template-preview"
    assert_field "What happened", with: "Subject: About Northstar renewal\n\n#{expected}"
    assert find("input[type=radio][value=message]", visible: :all).checked?

    click_button "Log activity"
    within "#timeline_deal_#{deal.id}" do
      assert_selector ".activity:first-child", text: "Subject: About Northstar renewal"
      assert_selector ".activity:first-child .activity__label", text: "Message"
    end
    assert_equal "kept", page.evaluate_script("window.pageMarker")
  end

  test "a contact's template preview can be closed and shows escaped values" do
    contact = contacts(:jordan)
    contact.update_columns(first_name: "<b>Jo</b>")
    visit_loaded contact_path(contact)
    find(".composer__templates > summary").click
    assert_selector ".composer__templates[open]"
    within(".composer__templates") { click_link "Follow-up check-in" }
    assert_selector ".template-preview pre", text: "Hi <b>Jo</b>, checking back in on our proposal."
    assert_no_selector ".template-preview pre b"
    find("button[aria-label='Close template']").click
    assert_no_selector ".template-preview"
  end
end
