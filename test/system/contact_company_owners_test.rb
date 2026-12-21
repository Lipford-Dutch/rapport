require "application_system_test_case"

# A person sets a contact's or company's owner on the form and inline, finds
# their own with the "Me" filter, and hands several to someone else at once.
class ContactCompanyOwnersTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "the form defaults to me, and the rail changes the owner inline" do
    visit new_contact_path
    fill_in "First name", with: "Ada"
    assert_equal users(:owner).id.to_s, find_field("Owner").value
    click_button "Create Contact"
    assert_text "Contact created."
    contact = Contact.order(:id).last
    assert_equal users(:owner), contact.owner

    within("turbo-frame#inline_owner_id_contact_#{contact.id}") do
      find("a[aria-label='Edit Owner']").click
      select users(:member).name, from: "Owner"
      click_button "Save"
    end
    assert_selector "turbo-frame#inline_owner_id_contact_#{contact.id}", text: users(:member).name
    assert_equal users(:member), contact.reload.owner

    visit new_company_path
    fill_in "Name", with: "Ada Works"
    select "None", from: "Owner"
    click_button "Create Company"
    assert_text "Company created."
    assert_nil Company.order(:id).last.owner
  end

  test "the Me filter finds my contacts, and a bulk change hands them over" do
    contacts(:maya).update!(owner: users(:owner))
    contacts(:jordan).update!(owner: users(:member))

    visit contacts_path
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Owner", from: "Field"
      select "Me", from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Owner is me"
    assert_selector "tr.table__row--clickable", count: 1
    assert_text contacts(:maya).full_name

    find("input[aria-label='Select #{contacts(:maya).full_name}']").check
    select "Change owner", from: "Action"
    select users(:member).name, from: "New owner"
    click_button "Apply"
    assert_text "1 contact reassigned."
    assert_equal users(:member), contacts(:maya).reload.owner
    assert_text "No contacts match the active filters."

    visit companies_path
    assert_selector ".table thead th", text: "Owner"
    find("input[aria-label='Select Harbor Books']").check
    select "Change owner", from: "Action"
    select users(:member).name, from: "New owner"
    click_button "Apply"
    assert_text "1 company reassigned."
    assert_selector "td[data-label='Owner']", text: users(:member).name
  end
end
