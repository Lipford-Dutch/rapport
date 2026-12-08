require "test_helper"

# The new custom field types in the web forms, inline edit, record rail and admin.
class CustomFieldTypesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
    @interests = CustomField.create!(record_type: "Contact", key: "interests", label: "Interests",
      field_type: "multi_select", options: [ "Email", "Phone" ])
    @opted_in = CustomField.create!(record_type: "Contact", key: "opted_in", label: "Opted in", field_type: "checkbox")
    CustomField.create!(record_type: "Contact", key: "budget", label: "Budget", field_type: "currency")
    CustomField.create!(record_type: "Contact", key: "homepage", label: "Homepage", field_type: "url")
    CustomField.create!(record_type: "Contact", key: "billing_email", label: "Billing email", field_type: "email")
    CustomField.create!(record_type: "Contact", key: "fax", label: "Fax", field_type: "phone")
    CustomField.create!(record_type: "Contact", key: "background", label: "Background", field_type: "textarea")
    @contact = contacts(:jordan)
  end

  test "the edit form has an input of the right kind for each type" do
    get edit_contact_path(@contact)
    assert_response :success
    assert_select "fieldset#contact_custom_fields_interests[aria-labelledby='contact_custom_fields_interests_label']" do
      assert_select "input[type=hidden][name='contact[custom_fields][interests][]'][value='']"
      assert_select "input[type=checkbox][name='contact[custom_fields][interests][]']", 2
    end
    assert_select "span#contact_custom_fields_interests_label", "Interests"
    assert_select "input[type=hidden][name='contact[custom_fields][opted_in]'][value='false']"
    assert_select "input[type=checkbox][name='contact[custom_fields][opted_in]'][value='true']"
    assert_select "input[type=number][name='contact[custom_fields][budget]'][step='0.01']"
    assert_select "input[type=url][name='contact[custom_fields][homepage]']"
    assert_select "input[type=email][name='contact[custom_fields][billing_email]']"
    assert_select "input[type=tel][name='contact[custom_fields][fax]']"
    assert_select "textarea[name='contact[custom_fields][background]']"
  end

  test "saving the form stores each type and the record page shows them" do
    patch contact_path(@contact), params: { contact: { custom_fields: {
      interests: [ "", "Phone", "Email" ], opted_in: "true", budget: "1234.5", homepage: "https://jordan.example/",
      billing_email: "ap@jordan.example", fax: "+1 555 010 2000", background: "Line one\r\nLine two"
    } } }
    assert_redirected_to contact_path(@contact)
    values = @contact.reload.custom_values
    assert_equal [ "Email", "Phone" ], values["interests"]
    assert_equal "true", values["opted_in"]
    assert_equal 1234.5, values["budget"]

    get contact_path(@contact)
    assert_select ".choices .choice", 2
    assert_select ".checkbox-value--yes", text: /Yes/
    assert_select "span.num", "$1,234.50"
    assert_select ".inline-field-row a[href='https://jordan.example/'][target='_blank']", "jordan.example"
    assert_select "a.inline-field a", 0, "a link value is never inside the click-to-edit link"
    assert_select ".inline-field-row__trigger[aria-label='Edit Homepage']"
    assert_select "a[href='mailto:ap@jordan.example']", "ap@jordan.example"
    assert_select "a[href='tel:+15550102000']", "+1 555 010 2000"
    assert_select "dd", text: /Line one\s*Line two/

    # Unticking every box clears the multi-select; the hidden field unticks the checkbox.
    patch contact_path(@contact), params: { contact: { custom_fields: { interests: [ "" ], opted_in: "false" } } }
    assert_not @contact.reload.custom_values.key?("interests")
    assert_equal "false", @contact.custom_values["opted_in"]
  end

  test "bad values are refused with the field's message" do
    patch contact_path(@contact), params: { contact: { custom_fields: { homepage: "javascript:alert(1)" } } }
    assert_response :unprocessable_entity
    assert_select ".field--error .hint", "must be a web address starting with http:// or https://"

    patch contact_path(@contact), params: { contact: { custom_fields: { interests: [ "Fax" ] } } }
    assert_response :unprocessable_entity
  end

  test "inline edit of a multi-select and a checkbox" do
    get edit_contact_path(@contact, field: "custom:interests")
    assert_response :success
    assert_select "turbo-frame[id='inline_custom:interests_contact_#{@contact.id}'] input[type=checkbox]", 2

    patch contact_path(@contact), params: { inline_field: "custom:interests", contact: { custom_fields: { interests: [ "", "Email" ] } } }
    assert_redirected_to contact_path(@contact)
    assert_equal [ "Email" ], @contact.reload.custom_values["interests"]

    get edit_contact_path(@contact, field: "custom:opted_in")
    assert_select "input[type=checkbox][name='contact[custom_fields][opted_in]']"
  end

  test "a saved view filters a list by a multi-select choice" do
    @contact.update!(custom_fields: { interests: [ "Phone" ] })
    get contacts_path(f: [ "custom.interests|eq|phone" ], cols: [ "interests" ])
    assert_response :success
    assert_select "a.table__name", text: /Jordan Ellis/
    assert_select "a.table__name", text: /Maya Patel/, count: 0
    assert_select "td .choice", "Phone"
  end

  test "the admin page offers every type and adds a multi-select with options" do
    get custom_fields_path(record_type: "Deal")
    CustomField::FIELD_TYPES.each do |type|
      assert_select "select[name='custom_field[field_type]'] option[value='#{type}']", CustomField.type_label(type)
    end

    post custom_fields_path, params: { custom_field: {
      record_type: "Deal", key: "channels", label: "Channels", field_type: "multi_select", options_text: "Web\nPhone"
    } }
    assert_redirected_to custom_fields_path(record_type: "Deal")
    field = CustomField.find_by!(record_type: "Deal", key: "channels")
    assert_equal %w[Web Phone], field.options

    get edit_custom_field_path(field)
    assert_select "dd", "Multi-select"
    assert_select "textarea[name='custom_field[options_text]']"
  end
end
