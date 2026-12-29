require "application_system_test_case"

class RecordEraseSystemTest < ApplicationSystemTestCase
  def open_more_actions_menu
    find("details.menu > summary[aria-label='More actions']").click
    assert_selector "details.menu[open]"
  end

  test "owner erases a contact via the menu and typed confirmation while keeping its deal unlinked" do
    contact = Contact.create!(first_name: "Morgan", last_name: "Kerr", email: "morgan@example.com")
    deal = Deal.create!(
      name: "Kerr Roof Repair", contact: contact, owner: users(:owner),
      pipeline: pipelines(:default), stage: stages(:lead)
    )
    contact.activities.create!(kind: "note", body: "Left voicemail", user: users(:owner))

    sign_in users(:owner)
    visit contact_path(contact)
    assert_selector "h1", text: "Morgan Kerr"

    open_more_actions_menu
    within("details.menu[open]") { click_link "Erase permanently…" }

    assert_selector "h1", text: "Erase Morgan Kerr permanently"
    assert_selector "[data-erase-unlinked] li", text: "1 deal"
    assert_selector "[data-erase-deleted] li", text: "1 timeline entry"
    assert_selector "button[disabled]", text: "Erase permanently"

    fill_in "confirmation", with: "DELETE Someone Else"
    assert_selector "button[disabled]", text: "Erase permanently"

    fill_in "confirmation", with: "DELETE Morgan Kerr"
    assert_selector "button:not([disabled])", text: "Erase permanently"

    click_button "Erase permanently"
    assert_text "Permanently erased Morgan Kerr."
    assert_not Contact.exists?(contact.id)
    assert_nil deal.reload.contact_id
  end

  test "regular member does not see Erase permanently in the menu" do
    sign_in users(:member)
    visit contact_path(contacts(:jordan))
    assert_selector "h1", text: "Jordan Ellis"

    open_more_actions_menu
    within("details.menu[open]") do
      assert_text "Archive"
      assert_no_text "Erase permanently"
    end
  end
end
