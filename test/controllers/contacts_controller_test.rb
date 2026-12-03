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
end
