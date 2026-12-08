require "test_helper"

# The richer custom field types: long text, currency, multi-select, checkbox,
# URL, email and phone, as the model reads, checks and stores them.
class CustomFieldTypesTest < ActiveSupport::TestCase
  setup do
    {
      "background" => [ "textarea", [] ],
      "budget" => [ "currency", [] ],
      "interests" => [ "multi_select", [ "Email", "Phone", "Text, SMS" ] ],
      "opted_in" => [ "checkbox", [] ],
      "homepage" => [ "url", [] ],
      "billing_email" => [ "email", [] ],
      "fax" => [ "phone", [] ]
    }.each do |key, (type, options)|
      CustomField.create!(record_type: "Contact", key: key, label: key.humanize, field_type: type, options: options)
    end
  end

  def contact_with(values)
    Contact.new(first_name: "Pat", custom_fields: values)
  end

  test "every type is offered with a readable label" do
    %w[textarea currency multi_select checkbox url email phone].each do |type|
      assert_includes CustomField::FIELD_TYPES, type
    end
    assert_equal "Multi-select", CustomField.type_label("multi_select")
    assert_equal "Long text", CustomField.new(field_type: "textarea").type_label
  end

  test "multi_select needs options like select; other new types drop them" do
    field = CustomField.new(record_type: "Deal", key: "tags_x", label: "X", field_type: "multi_select", options: [])
    assert_not field.valid?
    assert_includes field.errors[:options], "must include at least one choice"

    field = CustomField.create!(record_type: "Deal", key: "site", label: "Site", field_type: "url", options: [ "a" ])
    assert_equal [], field.options
  end

  test "long text keeps its lines" do
    contact = contact_with(background: "  First line\r\nSecond line  ")
    assert contact.save, contact.errors.full_messages.to_sentence
    assert_equal "First line\nSecond line", contact.reload.custom_value(:background)

    contact = contact_with(background: "x" * (ApplicationRecord::LONG_TEXT_MAX + 1))
    assert_not contact.valid?
    assert_match "too long", contact.errors[:custom_background].first
  end

  test "currency reads dollar signs and commas and rounds to the cent" do
    {
      "$1,234.56" => 1234.56, "1234.5" => 1234.5, "-$5" => -5, "10" => 10, "0.125" => 0.13, 99.999 => 100, 42 => 42
    }.each do |given, stored|
      contact = contact_with(budget: given)
      assert contact.save, "#{given.inspect}: #{contact.errors.full_messages.to_sentence}"
      assert_equal stored, contact.reload.custom_values["budget"], given.inspect
    end

    %w[abc 1,23 $$5 .].each do |bad|
      contact = contact_with(budget: bad)
      assert_not contact.valid?, bad
      assert_includes contact.errors[:custom_budget], "must be an amount, like 1234.56"
    end
  end

  test "multi_select stores chosen options in the field's order and spelling" do
    contact = contact_with(interests: [ "", "phone", "Email", "Phone" ])
    assert contact.save, contact.errors.full_messages.to_sentence
    assert_equal [ "Email", "Phone" ], contact.reload.custom_values["interests"]
    assert_equal [ "Email", "Phone" ], contact.custom_value(:interests)

    contact = contact_with(interests: "Text, SMS; email")
    assert contact.save, contact.errors.full_messages.to_sentence
    assert_equal [ "Email", "Text, SMS" ], contact.reload.custom_values["interests"]

    contact = contact_with(interests: "email, phone")
    assert contact.save
    assert_equal [ "Email", "Phone" ], contact.reload.custom_values["interests"]

    contact = contact_with(interests: [ "Email", "Fax" ])
    assert_not contact.valid?
    assert_includes contact.errors[:custom_interests], "includes Fax, which is not in the list"
  end

  test "an emptied multi_select is removed" do
    contact = Contact.create!(first_name: "Pat", custom_fields: { interests: [ "Email" ] })
    contact.update!(custom_fields: { interests: [ "" ] })
    assert_not contact.reload.custom_values.key?("interests")
  end

  test "a multi_select keeps a choice no longer offered while it is unchanged" do
    contact = Contact.create!(first_name: "Pat", custom_fields: { interests: [ "Email", "Phone" ] })
    CustomField.find_by!(key: "interests").update!(options_text: "Email\nText, SMS")
    contact.reload.update!(first_name: "Patricia", custom_fields: { interests: [ "Email", "Phone" ] })
    assert_equal [ "Email", "Phone" ], contact.reload.custom_values["interests"]
  end

  test "checkbox stores true or false from the usual words" do
    { true => "true", false => "false", "yes" => "true", "No" => "false", "1" => "true", "0" => "false", "on" => "true" }.each do |given, stored|
      contact = contact_with(opted_in: given)
      assert contact.save, "#{given.inspect}: #{contact.errors.full_messages.to_sentence}"
      assert_equal stored, contact.reload.custom_values["opted_in"]
      assert_equal stored == "true", contact.custom_value(:opted_in)
    end

    contact = contact_with(opted_in: "maybe")
    assert_not contact.valid?
    assert_includes contact.errors[:custom_opted_in], "must be yes or no"
  end

  test "a required checkbox is satisfied by no" do
    CustomField.find_by!(key: "opted_in").update!(required: true)
    assert contact_with(opted_in: "false").valid?
    assert_not Contact.new(first_name: "Pat").valid?
  end

  test "url must be http or https" do
    assert contact_with(homepage: " https://example.com/a?b=1 ").valid?
    assert contact_with(homepage: "http://example.com").valid?
    %w[javascript:alert(1) ftp://example.com example.com https:// mailto:a@b.example].each do |bad|
      contact = contact_with(homepage: bad)
      assert_not contact.valid?, bad
      assert_includes contact.errors[:custom_homepage], "must be a web address starting with http:// or https://"
    end
  end

  test "email must look like an address" do
    contact = contact_with(billing_email: " ap@example.com ")
    assert contact.save
    assert_equal "ap@example.com", contact.reload.custom_values["billing_email"]

    contact = contact_with(billing_email: "not an email")
    assert_not contact.valid?
    assert_includes contact.errors[:custom_billing_email], "must be an email address"
  end

  test "phone takes digits with separators and an extension" do
    [ "+1 (555) 010-2000", "555.010.2000 x12", "020 7946 0000 ext. 4" ].each do |phone|
      assert contact_with(fax: phone).valid?, phone
    end
    [ "call me", "12", "555-0100; DROP" ].each do |bad|
      contact = contact_with(fax: bad)
      assert_not contact.valid?, bad
      assert_includes contact.errors[:custom_fax], "must be a phone number"
    end
  end

  test "where_custom finds a multi_select choice and a checkbox word" do
    both = Contact.create!(first_name: "Both", custom_fields: { interests: [ "Email", "Phone" ], opted_in: true })
    email = Contact.create!(first_name: "Email", custom_fields: { interests: [ "Email" ], opted_in: "no" })

    assert_equal [ both, email ].sort, Contact.where_custom("interests", "email").to_a.sort
    assert_equal [ both ], Contact.where_custom("interests", "Phone").to_a
    assert_equal [ both ], Contact.where_custom("opted_in", "yes").to_a
    assert_equal [ email ], Contact.where_custom("opted_in", "false").to_a
  end

  test "currency filters compare as numbers" do
    small = Contact.create!(first_name: "Small", custom_fields: { budget: "900" })
    big = Contact.create!(first_name: "Big", custom_fields: { budget: "$12,000.50" })
    query = Rapport::Views::Query.new(record_type: "Contact", filters: [ { "field" => "custom.budget", "op" => "gt", "value" => "$1,000" } ])
    assert_equal [ big ], query.relation.to_a
    assert_equal [ small ], Contact.where_custom("budget", "900").to_a
  end

  test "permitted params ask for a list for a multi_select" do
    assert_includes Contact.permitted_custom_field_params, { "interests" => [] }
    assert_includes Contact.permitted_custom_field_params, "budget"
  end
end
