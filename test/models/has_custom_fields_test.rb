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

  test "adding a required field allows archiving, restoring, and editing unrelated fields on existing records" do
    existing = contacts(:maya)
    CustomField.create!(
      record_type: "Contact",
      key: "must_have",
      label: "Must have",
      field_type: "text",
      required: true
    )

    existing.archive!
    assert existing.reload.archived?

    existing.restore!
    assert existing.reload.active?

    existing.update!(phone: "555-9999")
    assert_equal "555-9999", existing.reload.phone

    # Creating a new record without the required field is still refused
    fresh = Contact.new(first_name: "Fresh")
    assert_not fresh.valid?
    assert_includes fresh.errors[:custom_must_have], "can't be blank"

    # Editing the required field itself to blank after it has a value is refused
    existing.update!(custom_fields: { must_have: "Provided" })
    existing.custom_fields = { must_have: "" }
    assert_not existing.valid?
    assert_includes existing.errors[:custom_must_have], "can't be blank"
  end

  test "removing a select option keeps existing records saveable until that field is changed" do
    tier = custom_fields(:contact_tier)
    contact = contacts(:jordan)
    assert_equal "Preferred", contact.custom_value(:account_tier)

    tier.update!(options: %w[Standard Enterprise])

    contact.update!(phone: "555-8888")
    assert_equal "555-8888", contact.reload.phone
    assert_equal "Preferred", contact.custom_value(:account_tier)

    contact.archive!
    contact.restore!
    assert_equal "Preferred", contact.reload.custom_value(:account_tier)

    contact.custom_fields = { account_tier: "Unknown" }
    assert_not contact.valid?
    assert_includes contact.errors[:custom_account_tier], "is not included in the list"

    contact.custom_fields = { account_tier: "Enterprise" }
    assert contact.save
    assert_equal "Enterprise", contact.reload.custom_value(:account_tier)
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

  test "deal lifecycle actions succeed when a deal lacks a newly-added required custom field" do
    deal = deals(:renewal)
    CustomField.create!(
      record_type: "Deal",
      key: "budget_code",
      label: "Budget code",
      field_type: "text",
      required: true
    )

    deal.advance!(by: users(:owner))
    assert_equal stages(:proposal), deal.reload.stage

    deal.move_to!(stages(:negotiation), by: users(:owner))
    assert_equal stages(:negotiation), deal.reload.stage

    deal.win!(by: users(:owner))
    assert deal.reload.won?

    deal.reopen!(by: users(:owner))
    assert deal.reload.open?

    deal.lose!(reason: "Timing", by: users(:owner))
    assert deal.reload.lost?

    deal.reopen!(by: users(:owner))
    assert deal.reload.open?

    deal.archive!
    assert deal.reload.archived?

    deal.restore!
    assert deal.reload.active?

    fresh = Deal.new(name: "New deal", contact: contacts(:maya), owner: users(:owner), stage: stages(:lead))
    assert_not fresh.valid?
    assert_includes fresh.errors[:custom_budget_code], "can't be blank"
  end

  test "a number too large to hold is refused, not saved as nothing" do
    contact = Contact.new(first_name: "Huge", custom_fields: { priority_score: ("9" * 310) + ".0" })
    assert_not contact.valid?
    assert_includes contact.errors[:custom_priority_score], "is too large"

    [ "9" * 400, 10**400, 2**63, -(2**63) - 1 ].each do |huge|
      contact.custom_fields = { priority_score: huge }
      assert_not contact.valid?, huge.to_s.first(12)
      assert_includes contact.errors[:custom_priority_score], "is too large"
    end

    [ "12.5", (2**63) - 1, -(2**63), 1.0e300 ].each do |fine|
      contact.custom_fields = { priority_score: fine }
      assert contact.valid?, fine.to_s
    end
  end

  test "non-finite numbers in custom_fields or custom_values are refused and keep the stored value" do
    contact = contacts(:jordan)
    assert_equal 80, contact.custom_value(:priority_score)

    [ Float::INFINITY, -Float::INFINITY, Float::NAN, BigDecimal::INFINITY ].each do |bad|
      contact.reload
      contact.custom_fields = { priority_score: bad }
      assert_not contact.valid?, "custom_fields= with #{bad.inspect}"
      assert_includes contact.errors[:custom_priority_score], "must be a number"
      assert_equal 80, contact.reload.custom_value(:priority_score)

      contact.custom_values = contact.custom_values.merge("priority_score" => bad)
      assert_not contact.valid?, "custom_values= with #{bad.inspect}"
      assert_includes contact.errors[:custom_priority_score], "must be a number"
      assert_equal 80, contact.reload.custom_value(:priority_score)
    end
  end

  test "BigDecimal values coerce to whole integers, floats, or too-large errors" do
    contact = Contact.new(first_name: "Decimal")

    value, error = contact.send(:coerce_number, BigDecimal("42.0"))
    assert_nil error
    assert_equal 42, value
    assert_kind_of Integer, value

    value, error = contact.send(:coerce_number, BigDecimal("12.5"))
    assert_nil error
    assert_equal 12.5, value

    value, error = contact.send(:coerce_number, BigDecimal("99999999999999999999999"))
    assert_nil value
    assert_equal "is too large", error

    value, error = contact.send(:coerce_number, BigDecimal::INFINITY)
    assert_nil value
    assert_equal "must be a number", error
  end

  test "a refused non-finite number is still refused on a second validation after another field was normalized" do
    contact = contacts(:jordan)
    contact.update!(custom_fields: { priority_score: 7 })
    contact.custom_values = contact.custom_values.merge("priority_score" => Float::INFINITY, "account_tier" => " Standard ")

    assert_not contact.valid?
    assert_not contact.valid?, "the second pass must not forget the refusal"
    assert_not contact.save
    assert_equal 7, contact.reload.custom_values["priority_score"]
  end
end
