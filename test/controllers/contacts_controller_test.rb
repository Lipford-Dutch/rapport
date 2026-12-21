require "test_helper"

class ContactsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "index lists active contacts and supports archived filter and sorting" do
    get contacts_path
    assert_response :success
    assert_select "a.table__name", text: /Jordan Ellis/
    assert_select "a.table__name", text: /Devon Brooks/, count: 0

    get contacts_path(archived: "1")
    assert_response :success
    assert_select "a.table__name", text: /Devon Brooks/
    assert_select "a.table__name", text: /Jordan Ellis/, count: 0

    get contacts_path(sort: "email", dir: "desc")
    assert_response :success

    get contacts_path(sort: "invalid_col", dir: "bad")
    assert_response :success
  end

  test "show, new, create, edit, update, archive, restore" do
    contact = contacts(:jordan)

    get contact_path(contact)
    assert_response :success
    assert_select "h1", "Jordan Ellis"

    get new_contact_path
    assert_response :success

    assert_difference -> { Contact.count }, 1 do
      post contacts_path, params: {
        contact: {
          first_name: "Riley",
          last_name: "Quinn",
          email: "riley@northstar.example",
          phone: "555-0199",
          title: "Coordinator",
          company_id: companies(:northstar).id,
          external_id: "cont-riley",
          notes: "Met at conference."
        }
      }
    end
    created = Contact.find_by!(external_id: "cont-riley")
    assert_redirected_to contact_path(created)

    get edit_contact_path(created)
    assert_response :success

    patch contact_path(created), params: { contact: { title: "Lead Coordinator" } }
    assert_redirected_to contact_path(created)
    assert_equal "Lead Coordinator", created.reload.title

    patch archive_contact_path(created)
    assert_redirected_to contact_path(created)
    assert created.reload.archived?

    patch restore_contact_path(created)
    assert_redirected_to contact_path(created)
    assert created.reload.active?
  end

  test "blank notes are one quiet line; written notes lead the workspace; custom field groups fold" do
    contact = contacts(:jordan)
    get contact_path(contact)
    assert_select ".notes-body", "Prefers morning calls."
    assert_select "a.notes-add", 0
    assert_select "details.fact-group--collapsible[open] > summary .fact-group__title"

    contact.update!(notes: "")
    get contact_path(contact)
    assert_select "#contact-notes-heading", 0
    assert_select "a.notes-add[href='#{edit_contact_path(contact, anchor: 'contact_notes')}']", text: /About this contact/

    company = companies(:northstar)
    company.update!(notes: nil)
    get company_path(company)
    assert_select "a.notes-add[href='#{edit_company_path(company, anchor: 'company_notes')}']"
  end

  test "invalid create and update return 422" do
    post contacts_path, params: { contact: { first_name: "" } }
    assert_response :unprocessable_entity

    patch contact_path(contacts(:jordan)), params: { contact: { first_name: "" } }
    assert_response :unprocessable_entity
  end

  test "there is no destroy route for contacts" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/contacts/#{contacts(:jordan).id}", method: :delete)
    end
  end

  test "rejects bad values for each custom field type and missing required text" do
    custom_fields(:contact_source).update!(required: true)
    contact = contacts(:jordan)

    patch contact_path(contact), params: { contact: { custom_fields: { referral_source: "" } } }
    assert_response :unprocessable_entity

    patch contact_path(contact), params: { contact: { custom_fields: { priority_score: "abc" } } }
    assert_response :unprocessable_entity

    patch contact_path(contact), params: { contact: { custom_fields: { renewal_date: "2026-02-30" } } }
    assert_response :unprocessable_entity

    patch contact_path(contact), params: { contact: { custom_fields: { account_tier: "Unknown" } } }
    assert_response :unprocessable_entity
  end

  test "supports inline edit for built-in and custom fields, custom columns, sorting, and tag filter" do
    contact = contacts(:jordan)

    get edit_contact_path(contact, field: "custom:priority_score")
    assert_response :success
    assert_select "turbo-frame[id='inline_custom:priority_score_contact_#{contact.id}']"

    patch contact_path(contact), params: {
      inline_field: "custom:priority_score",
      contact: { custom_fields: { priority_score: "not-a-number" } }
    }
    assert_response :unprocessable_entity

    patch contact_path(contact), params: {
      inline_field: "custom:priority_score",
      contact: { custom_fields: { priority_score: "92" } }
    }
    assert_redirected_to contact_path(contact)
    assert_equal 92, contact.reload.custom_value(:priority_score)

    get contacts_path(cols: [ "priority_score" ], sort: "custom:priority_score", dir: "desc", tag: "vip")
    assert_response :success
    assert_select ".chip--filter", text: /Tag is vip/
    assert_select "th", text: /Priority score/
    assert_select "a.table__name", text: /Jordan Ellis/
    assert_select "a.table__name", text: /Maya Patel/, count: 0
  end

  test "shows and preserves stale select option on record page and edit form" do
    custom_fields(:contact_tier).update!(options: %w[Standard Enterprise])
    contact = contacts(:jordan)

    get contact_path(contact)
    assert_response :success
    assert_select "dd", text: /Preferred \(no longer an option\)/

    get edit_contact_path(contact)
    assert_response :success
    assert_select "select[name='contact[custom_fields][account_tier]'] option[selected='selected'][value='Preferred']",
      text: "Preferred (no longer an option)"

    patch contact_path(contact), params: {
      contact: { phone: "555-7777", custom_fields: { account_tier: "Preferred" } }
    }
    assert_redirected_to contact_path(contact)
    assert_equal "555-7777", contact.reload.phone
    assert_equal "Preferred", contact.custom_value(:account_tier)
  end
end
