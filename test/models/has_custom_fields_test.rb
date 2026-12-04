require "test_helper"

class HasCustomFieldsTest < ActiveSupport::TestCase
  test "validates and normalizes text, number, date, and select values" do
    contact = Contact.new(
      first_name: "Sam",
      custom_fields: {
        referral_source: "  Conference  ",
        priority_score: "42.5",
        renewal_date: "2026-09-01",
        account_tier: "Enterprise"
      }
    )

    assert contact.valid?, contact.errors.full_messages.join(", ")
    assert_equal "Conference", contact.custom_value(:referral_source)
    assert_equal 42.5, contact.custom_value(:priority_score)
    assert_equal Date.new(2026, 9, 1), contact.custom_value(:renewal_date)
    assert_equal "2026-09-01", contact.custom_values["renewal_date"]
    assert_equal "Enterprise", contact.custom_value(:account_tier)
  end

  test "normalizes integer strings to integers" do
    contact = Contact.create!(first_name: "Int", custom_fields: { priority_score: "95" })
    assert_equal 95, contact.reload.custom_values["priority_score"]
    assert_kind_of Integer, contact.custom_value(:priority_score)
  end

  test "rejects invalid values for number, date, and select" do
    contact = Contact.new(
      first_name: "Bad",
      custom_fields: {
        priority_score: "not-a-number",
        renewal_date: "2026-02-30",
        account_tier: "InvalidTier"
      }
    )

    assert_not contact.valid?
    assert_includes contact.errors[:custom_priority_score], "must be a number"
    assert_includes contact.errors[:custom_renewal_date], "must be a valid date (YYYY-MM-DD)"
    assert_includes contact.errors[:custom_account_tier], "is not included in the list"
    assert_includes contact.errors.full_messages, "Priority score must be a number"
  end

  test "enforces required custom fields" do
    custom_fields(:contact_source).update!(required: true)

    contact = Contact.new(first_name: "Missing")
    assert_not contact.valid?
    assert_includes contact.errors[:custom_referral_source], "can't be blank"
    assert_includes contact.errors.full_messages, "Referral source can't be blank"

    contact.custom_fields = { referral_source: "Partner" }
    assert contact.valid?
  end

  test "retiring a field hides it from validation and keeps stored values across saves and restore" do
    field = custom_fields(:contact_source)
    contact = contacts(:jordan)
    assert_equal "Web", contact.custom_value(:referral_source)

    field.retire!
    contact.update!(title: "VP Operations")
    assert_equal "Web", contact.reload.custom_values["referral_source"]

    field.restore!
    assert_equal "Web", contact.reload.custom_value(:referral_source)
  end

  test "never drops unknown keys in custom_values" do
    contact = contacts(:jordan)
    contact.update_column(:custom_values, contact.custom_values.merge("future_pack_key" => "kept"))
    contact.reload
    contact.update!(title: "Director")

    assert_equal "kept", contact.reload.custom_values["future_pack_key"]
  end

  test "where_custom and order_by_custom filter and sort safely" do
    assert_equal [ contacts(:jordan).id ], Contact.active.where_custom("account_tier", "Preferred").pluck(:id)
    assert_equal [ contacts(:jordan).id ], Contact.active.where_custom("priority_score", "80").pluck(:id)
    assert_equal [], Contact.active.where_custom("unknown_key", "x").pluck(:id)
    assert_equal [], Contact.active.where_custom("priority_score'; DROP TABLE contacts; --", "80").pluck(:id)

    asc = Contact.active.order_by_custom("priority_score", "asc").pluck(:id)
    desc = Contact.active.order_by_custom("priority_score", "desc").pluck(:id)
    assert_equal [ contacts(:maya).id, contacts(:jordan).id ], asc
    assert_equal [ contacts(:jordan).id, contacts(:maya).id ], desc
  end

  test "sorted_by supports custom:<key> and falls back on unknown custom key" do
    desc = Contact.active.sorted_by("custom:priority_score", "desc").pluck(:id)
    assert_equal [ contacts(:jordan).id, contacts(:maya).id ], desc

    fallback = Contact.active.sorted_by("custom:not_defined", "desc").pluck(:id)
    assert_equal Contact.active.sorted_by("name", "desc").pluck(:id), fallback
  end
end
