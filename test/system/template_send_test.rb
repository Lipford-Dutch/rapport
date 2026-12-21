require "application_system_test_case"

# The composer's template preview before and after the text leaves for the
# person's own Mail or Messages app: a warning that names each blank, and a
# one-click "Log this message".
class TemplateSendTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    @deal = deals(:renewal)
  end

  def visit_loaded(path)
    visit path
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const ready = () => document.fonts.ready.then(() => done(true))
      document.readyState === "complete" ? ready() : window.addEventListener("load", ready, { once: true })
    JS
    # Opening Mail or Messages would leave the browser: keep the page here.
    page.execute_script(<<~JS)
      window.openedApps = []
      document.addEventListener("click", (event) => {
        const link = event.target.closest('a[href^="mailto:"], a[href^="sms:"]')
        if (link) { event.preventDefault(); window.openedApps.push(link.href) }
      }, true)
    JS
  end

  def open_template(name)
    find(".composer__templates > summary", text: "Use template").click
    within(".composer__templates") { click_link name }
    find(".template-preview")
  end

  test "the preview names every blank before the text is sent" do
    MessageTemplate.create!(key: "blanks", name: "Blanks", kind: "message",
      body: "Hi {{contact.first_name}}, {{user.first_name}} at {{business.name}}. See you at [appointment time]. {{store}}")
    visit_loaded deal_path(@deal)

    preview = open_template("Blanks")
    assert_equal "Hi Jordan, Alex at . See you at [appointment time]. {{store}}", preview.find("pre[data-template-body]").text
    warning = preview.find(".template-preview__unfilled")
    assert_text "Check before sending. 3 blanks are still in the text"
    assert_equal [ "{{business.name}} has no value here", "[appointment time] is for you to write", "{{store}} is not a variable, so it stays as written" ],
      warning.all("li").map(&:text)
    assert_text "An owner sets the business name and phone in Settings, General."
    # The warning sits above the send buttons, and they point to it.
    assert_equal warning[:id], preview.find_link("Open in SMS")["aria-describedby"]
    assert_equal warning[:id], preview.find_button("Copy")["aria-describedby"]
  end

  test "a template with nothing left blank shows no warning" do
    Rapport::Templates::Business.update(name: "Northside", phone: "555-0100")
    MessageTemplate.create!(key: "complete", name: "Complete", kind: "message", body: "Hi {{contact.first_name}}, {{business.name}} here.")
    visit_loaded deal_path(@deal)

    preview = open_template("Complete")
    assert_equal "Hi Jordan, Northside here.", preview.find("pre[data-template-body]").text
    assert_no_selector ".template-preview__unfilled"
    assert_nil preview.find_button("Copy")["aria-describedby"].presence
  end

  test "after Open in Mail, one click logs the text as a Message" do
    MessageTemplate.create!(key: "mailed", name: "Mailed", kind: "email", subject: "About {{deal.name}}", body: "Hi {{contact.first_name}}, a note.")
    visit_loaded deal_path(@deal)

    preview = open_template("Mailed")
    assert_no_button "Log this message"
    preview.click_link "Open in Mail"
    assert_equal 1, page.evaluate_script("window.openedApps.length")
    assert_equal 0, Activity.where(subject: @deal, body: "Subject: About Northstar renewal\n\nHi Jordan, a note.").count,
      "nothing is logged until asked"

    click_button "Log this message"
    within "#timeline_deal_#{@deal.id}" do
      assert_selector ".activity:first-child", text: "Subject: About Northstar renewal"
      assert_selector ".activity:first-child .activity__label", text: "Message"
    end
    assert_no_selector ".template-preview"
    activity = Activity.where(subject: @deal).order(:id).last
    assert_equal [ "message", "Subject: About Northstar renewal\n\nHi Jordan, a note.", users(:owner) ], [ activity.kind, activity.body, activity.user ]
  end

  test "after Open in SMS on a contact, a call template is still logged as a Message" do
    MessageTemplate.create!(key: "texted", name: "Texted", kind: "call", body: "Hi {{contact.first_name}}, call you later.")
    contact = contacts(:jordan)
    visit_loaded contact_path(contact)

    preview = open_template("Texted")
    preview.click_link "Open in SMS"
    click_button "Log this message"
    within "#timeline_contact_#{contact.id}" do
      assert_selector ".activity:first-child", text: "Hi Jordan, call you later."
      assert_selector ".activity:first-child .activity__label", text: "Message"
    end
  end
end
