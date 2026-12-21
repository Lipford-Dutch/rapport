require "application_system_test_case"

# The template form's merge variables go in at the cursor with a click.
class TemplateFormVariablesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "a click puts a variable at the cursor in the message or the subject" do
    visit new_template_path
    assert_selector "h1", text: "New template"
    fill_in "Name", with: "Priority note"
    fill_in "Message", with: "Hi , thanks."
    page.execute_script("const f = document.getElementById('message_template_body'); f.focus(); f.setSelectionRange(3, 3)")

    within(".merge-variables__group[aria-label='Contact variables']") { click_button "First name" }
    assert_field "Message", with: "Hi {{contact.first_name}}, thanks."

    find_field("Subject").click
    within(".merge-variables__group[aria-label='Deal variables']") { click_button "Priority" }
    assert_field "Subject", with: "{{deal.custom.deal_priority}}"

    click_button "Save template"
    assert_text "Added the template Priority note."
    template = MessageTemplate.find_by!(name: "Priority note")
    assert_equal [ "{{deal.custom.deal_priority}}", "Hi {{contact.first_name}}, thanks." ], [ template.subject, template.body ]
  end
end
