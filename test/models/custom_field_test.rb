require "test_helper"

class CustomFieldTest < ActiveSupport::TestCase
  test "validates record_type, key format, uniqueness per record type, label, and field_type" do
    field = CustomField.new(record_type: "Unknown", key: "Bad-Key!", label: "", field_type: "boolean")
    assert_not field.valid?
    assert_includes field.errors[:record_type], "is not included in the list"
    assert_includes field.errors[:key], "must use lowercase letters, numbers, and underscores, starting with a letter"
    assert_includes field.errors[:label], "can't be blank"
    assert_includes field.errors[:field_type], "is not included in the list"

    duplicate = CustomField.new(
      record_type: "Contact",
      key: custom_fields(:contact_source).key,
      label: "Duplicate",
      field_type: "text"
    )
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:key], "has already been taken"

    same_key_other_type = CustomField.new(
      record_type: "Company",
      key: custom_fields(:contact_source).key,
      label: "Referral source",
      field_type: "text"
    )
    assert same_key_other_type.valid?
  end

  test "key is immutable once created" do
    field = custom_fields(:contact_source)
    field.key = "new_key"
    assert_not field.valid?
    assert_includes field.errors[:key], "cannot be changed once created"
  end

  test "select field requires at least one option and normalizes choices" do
    field = CustomField.new(record_type: "Contact", key: "status_pick", label: "Status", field_type: "select", options: [])
    assert_not field.valid?
    assert_includes field.errors[:options], "must include at least one choice"

    field.options_text = " Open \n\n Closed \n Open "
    assert field.valid?
    assert_equal %w[Open Closed], field.options
  end

  test "non-select fields clear options" do
    field = CustomField.create!(
      record_type: "Contact",
      key: "plain_note",
      label: "Plain note",
      field_type: "text",
      options: %w[Ignored]
    )
    assert_equal [], field.options
  end

  test "retire! and restore! toggle retired_at" do
    field = custom_fields(:contact_source)
    assert field.active?

    field.retire!
    assert field.retired?
    assert_not_includes CustomField.active, field

    field.restore!
    assert field.active?
    assert_includes CustomField.active, field
  end

  test "move_up! and move_down! reorder fields within record_type" do
    first = custom_fields(:contact_source)
    second = custom_fields(:contact_priority)
    assert_operator first.position, :<, second.position

    second.move_up!
    assert_operator second.reload.position, :<, first.reload.position

    second.move_down!
    assert_operator first.reload.position, :<, second.reload.position
  end

  test "grouped_active_for returns ungrouped fields first then named groups" do
    sections = CustomField.grouped_active_for("Contact")
    assert_equal [ nil, "Qualification" ], sections.map(&:first)
    assert_equal [ "referral_source" ], sections.first.last.map(&:key)
    assert_equal %w[priority_score renewal_date account_tier], sections.last.last.map(&:key)
  end
end
