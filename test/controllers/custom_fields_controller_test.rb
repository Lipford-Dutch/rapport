require "test_helper"

class CustomFieldsControllerTest < ActionDispatch::IntegrationTest
  test "member is refused on all custom fields admin actions" do
    sign_in_as(users(:member))
    field = custom_fields(:contact_source)

    get custom_fields_path
    assert_response :forbidden

    post custom_fields_path, params: {
      custom_field: { record_type: "Contact", key: "extra", label: "Extra", field_type: "text" }
    }
    assert_response :forbidden

    get edit_custom_field_path(field)
    assert_response :forbidden

    patch custom_field_path(field), params: { custom_field: { label: "Changed" } }
    assert_response :forbidden

    patch move_up_custom_field_path(field)
    assert_response :forbidden

    patch move_down_custom_field_path(field)
    assert_response :forbidden

    patch retire_custom_field_path(field)
    assert_response :forbidden

    patch restore_custom_field_path(custom_fields(:contact_retired))
    assert_response :forbidden
  end

  test "owner can add, relabel, group, edit select options, reorder, retire, and restore fields" do
    sign_in_as(users(:owner))

    get custom_fields_path(record_type: "Contact")
    assert_response :success
    assert_select "td", text: "Referral source"

    assert_difference -> { CustomField.count }, 1 do
      post custom_fields_path, params: {
        custom_field: {
          record_type: "Contact",
          key: "contact_channel",
          label: "Channel",
          field_type: "select",
          group_name: "Outreach",
          options_text: "Email\nPhone\nIn person",
          required: "0"
        }
      }
    end

    created = CustomField.find_by!(record_type: "Contact", key: "contact_channel")
    assert_redirected_to custom_fields_path(record_type: "Contact")
    assert_equal [ "Email", "Phone", "In person" ], created.options

    get edit_custom_field_path(created)
    assert_response :success
    assert_select "dd.mono", text: "contact_channel"

    patch custom_field_path(created), params: {
      custom_field: {
        key: "hacked_key",
        label: "Preferred channel",
        group_name: "Communication",
        options_text: "Email\nPhone\nChat"
      }
    }
    assert_redirected_to custom_fields_path(record_type: "Contact")
    created.reload
    assert_equal "contact_channel", created.key
    assert_equal "Preferred channel", created.label
    assert_equal "Communication", created.group_name
    assert_equal [ "Email", "Phone", "Chat" ], created.options

    patch move_up_custom_field_path(created)
    assert_redirected_to custom_fields_path(record_type: "Contact")

    patch move_down_custom_field_path(created)
    assert_redirected_to custom_fields_path(record_type: "Contact")

    patch retire_custom_field_path(created)
    assert_redirected_to custom_fields_path(record_type: "Contact")
    assert created.reload.retired?

    patch restore_custom_field_path(created)
    assert_redirected_to custom_fields_path(record_type: "Contact")
    assert created.reload.active?
  end

  test "invalid create and update return 422" do
    sign_in_as(users(:owner))

    post custom_fields_path, params: {
      custom_field: { record_type: "Contact", key: "Bad Key", label: "", field_type: "select", options_text: "" }
    }
    assert_response :unprocessable_entity

    patch custom_field_path(custom_fields(:contact_tier)), params: {
      custom_field: { label: "", options_text: "" }
    }
    assert_response :unprocessable_entity
  end

  test "there is no destroy route for custom_fields" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/custom_fields/#{custom_fields(:contact_source).id}", method: :delete)
    end
  end
end
