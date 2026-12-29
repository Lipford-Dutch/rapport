require "application_system_test_case"

class ScalePassTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "timeline loads older activity incrementally without a full page reload" do
    contact = contacts(:maya)
    base_time = Time.utc(2026, 7, 1, 12, 0, 0)
    32.times do |i|
      contact.activities.create!(
        kind: "note",
        body: "Paged note #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.minutes
      )
    end

    visit contact_path(contact)
    page.execute_script("window.timelineMarker = 'kept'")

    assert_selector "#timeline_contact_#{contact.id} li.activity", count: Activity::TIMELINE_PAGE_SIZE
    assert_text "Paged note 1"
    assert_no_text "Paged note 32"
    assert_link "Load older activity"

    click_link "Load older activity"

    assert_selector "#timeline_contact_#{contact.id} li.activity", count: 32
    assert_text "Paged note 32"
    assert_no_link "Load older activity"
    assert_equal "kept", page.evaluate_script("window.timelineMarker")
  end

  test "searchable combobox picks contact and company on forms and inline edits" do
    visit new_deal_path
    fill_in "Name", with: "Combobox scale deal"

    # Search by email in the contact combobox and choose via keyboard.
    contact_input = find_field("Contact")
    contact_input.click
    contact_input.fill_in with: "maya@harbor"
    assert_selector ".combobox__option", text: "Maya Patel"
    contact_input.send_keys(:enter)

    # Search for a different company and click the result.
    pick_option "Northstar Supply", from: "Company", search: "North"
    fill_in "Value", with: "9500"
    click_button "Add deal"

    assert_selector "h1", text: "Combobox scale deal"
    assert_link "Maya Patel"
    assert_link "Northstar Supply"

    # Inline-edit Company on a contact: switch it, then clear it.
    visit contact_path(contacts(:maya))
    find("a[aria-label='Edit Company']").click
    within ".inline-edit" do
      pick_option "Northstar Supply", from: "Company", search: "Northstar"
      click_button "Save"
    end
    assert_link "Northstar Supply"

    find("a[aria-label='Edit Company']").click
    within ".inline-edit" do
      # Autofocus opens the list. Clearing before that would leave it over Save.
      assert_selector ".combobox__option"
      find(".combobox__clear").click
      click_button "Save"
    end
    assert_no_link "Northstar Supply"
    assert_nil contacts(:maya).reload.company_id
  end

  test "combobox drops late responses from earlier queries so Enter never picks a stale option" do
    visit new_deal_path

    # Delay the first (unfiltered) picker fetch so it resolves AFTER the user types a filter.
    page.execute_script(<<~JS)
      window.__origFetch = window.fetch
      window.__delayedResolve = null
      window.__delayedAborted = false
      let firstPicker = true
      window.fetch = (input, init = {}) => {
        const url = typeof input === "string" ? input : input.url
        if (firstPicker && url.includes("/pickers/contacts") && !url.includes("q=")) {
          firstPicker = false
          return new Promise((resolve, reject) => {
            if (init.signal) {
              init.signal.addEventListener("abort", () => {
                window.__delayedAborted = true
                reject(new DOMException("Aborted", "AbortError"))
              })
            }
            window.__delayedResolve = () => resolve(new Response(
              JSON.stringify({ results: [{ id: 201, label: "Jordan Ellis", subtitle: "Northstar Supply" }] }),
              { status: 200, headers: { "Content-Type": "application/json" } }
            ))
          })
        }
        return window.__origFetch(input, init)
      }
    JS

    contact_input = find_field("Contact")
    contact_input.click
    # Type a new query while the first fetch is still in flight.
    contact_input.fill_in with: "maya@harbor"
    assert_equal true, page.evaluate_script("window.__delayedAborted")

    # Even if a stale resolver tries to fire, only Maya Patel appears and Enter selects her.
    page.execute_script("window.__delayedResolve && window.__delayedResolve()")
    assert_selector ".combobox__option", text: "Maya Patel"
    assert_no_selector ".combobox__option", text: "Jordan Ellis"
    contact_input.send_keys(:enter)

    assert_equal contacts(:maya).id.to_s, find("#deal_contact_id_value", visible: :all).value
  ensure
    page.execute_script("if (window.__origFetch) window.fetch = window.__origFetch")
  end

  test "backdating an activity older than page 1 shows a confirmation notice and appears when loading older activity" do
    contact = contacts(:maya)
    base_time = Time.utc(2026, 7, 1, 12, 0, 0)
    26.times do |i|
      contact.activities.create!(
        kind: "note",
        body: "Recent note #{i + 1}",
        user: users(:owner),
        occurred_at: base_time - i.hours
      )
    end

    visit contact_path(contact)
    within "#composer_contact_#{contact.id}" do
      fill_in "What happened", with: "Old intro meeting"
      page.execute_script("document.querySelector('.composer .when-field__input').value = '2025-01-10T09:30'")
      click_button "Log activity"
    end

    assert_selector "#timeline_notice_contact_#{contact.id} .flash", text: /Logged on .*further down the timeline/
    assert_no_text "Old intro meeting"

    click_link "Load older activity"
    assert_text "Old intro meeting"
  end
end
