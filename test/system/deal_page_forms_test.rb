require "application_system_test_case"

# The template picker, folded field groups, the notes link and the photo field (#116).
class DealPageFormsTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "the template picker follows the composer's kind and searches past eight templates" do
    MessageTemplate.create!(name: "Call script", kind: "call", body: "Hi")
    7.times { |i| MessageTemplate.create!(name: "Email #{i + 1}", kind: "email", body: "Hi") }
    pipelines(:long).update!(pack_name: "trade")
    MessageTemplate.create!(name: "Other pipeline only", kind: "note", body: "Hi", pack_name: "trade")

    visit deal_path(deals(:renewal))
    find("summary", text: "Use template").click
    within ".composer__template-list" do
      assert_no_text "Other pipeline only"
      assert_selector "[data-template-picker-target='matching']", visible: :hidden
      assert_selector ".menu__heading", visible: :hidden
    end

    find(".segmented label", text: "Call").click
    find("summary", text: "Use template").click unless page.has_css?(".composer__templates[open]", wait: 0)
    within ".composer__template-list" do
      assert_selector "[data-template-picker-target='matching'] .menu__item", count: 1, text: "Call script"
      assert_selector ".menu__heading", text: "Other templates"

      fill_in "Search templates", with: "email 3"
      assert_selector ".menu__item", count: 1, text: "Email 3"
      assert_no_selector ".menu__heading"
      fill_in "Search templates", with: "nothing like it"
      assert_text "No templates match."
    end
  end

  test "another pack's field group starts folded on the new-deal form and opens on a click" do
    pipelines(:long).update!(pack_name: "trade")
    CustomField.create!(record_type: "Deal", key: "trade_unit", label: "Unit", field_type: "text", group_name: "Trade", pack_name: "trade", position: 5)

    visit new_deal_path
    assert_no_field "Unit"
    find("summary", text: "Trade").click
    fill_in "Unit", with: "A-1"
    fill_in "Name", with: "Folded fields deal"
    pick_option "Maya Patel", from: "Contact"
    click_button "Add deal"
    assert_selector "h1", text: "Folded fields deal"
    assert_equal "A-1", Deal.find_by!(name: "Folded fields deal").custom_values["trade_unit"]
  end

  test "the contact's notes link reads About this contact, and the photo field shows one placeholder" do
    contacts(:maya).update!(notes: nil)
    visit contact_path(contacts(:maya))
    click_link "About this contact…"
    assert_field "About this contact"

    visit new_contact_path
    assert_selector ".picture-field .avatar", count: 1, visible: true
  end
end
