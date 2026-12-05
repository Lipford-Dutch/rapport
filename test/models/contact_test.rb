require "test_helper"

class ContactTest < ActiveSupport::TestCase
  test "validates first_name, email format, and unique external_id" do
    contact = Contact.new(first_name: "", email: "not-an-email", external_id: contacts(:jordan).external_id)
    assert_not contact.valid?
    assert_includes contact.errors[:first_name], "can't be blank"
    assert_includes contact.errors[:email], "is invalid"
    assert_includes contact.errors[:external_id], "has already been taken"
  end

  test "allows blank external_id on multiple contacts" do
    first = Contact.create!(first_name: "A", external_id: "   ")
    second = Contact.create!(first_name: "B", external_id: "")
    assert_nil first.external_id
    assert_nil second.external_id
  end

  test "full_name joins first and last name" do
    assert_equal "Jordan Ellis", contacts(:jordan).full_name
    assert_equal "Solo", Contact.new(first_name: "Solo", last_name: "").full_name
  end

  test "archivable concern archives and restores" do
    contact = contacts(:jordan)
    assert contact.active?

    contact.archive!
    assert contact.archived?
    assert_not_includes Contact.active, contact
    assert_includes Contact.archived, contact

    contact.restore!
    assert contact.active?
    assert_includes Contact.active, contact
  end

  test "sorted_by uses allow-listed columns and falls back to default" do
    asc = Contact.active.sorted_by("name", "asc").pluck(:id)
    desc = Contact.active.sorted_by("name", "desc").pluck(:id)
    assert_equal [ contacts(:jordan).id, contacts(:maya).id ], asc
    assert_equal [ contacts(:maya).id, contacts(:jordan).id ], desc

    fallback = Contact.active.sorted_by("email; DROP TABLE contacts", "asc").pluck(:id)
    assert_equal asc, fallback
  end

  test "company_id must refer to an existing company on create and update, and blank clears it" do
    [ 99_999, -1, "abc" ].each do |bad_id|
      created = Contact.new(first_name: "Bad", company_id: bad_id)
      assert_not created.valid?, "create with company_id=#{bad_id.inspect}"
      assert_includes created.errors.full_messages, "Company must exist"

      contact = contacts(:jordan)
      contact.company_id = bad_id
      assert_not contact.valid?, "update with company_id=#{bad_id.inspect}"
      assert_includes contact.errors.full_messages, "Company must exist"
    end

    contact = contacts(:jordan)
    assert contact.update(company_id: "")
    assert_nil contact.reload.company_id
  end

  test "enforces 200-char short text and 100,000-char long text limits across models" do
    c = Contact.new(first_name: "a" * 201, notes: "n" * 100_001, tag_list: "t" * 65)
    assert_not c.valid?
    assert c.errors[:first_name].any?
    assert c.errors[:notes].any?
    assert c.errors[:tags].any?

    v = SavedView.new(record_type: "Contact", name: "v" * 201)
    assert_not v.valid?
    assert v.errors[:name].any?

    a = Activity.new(subject: contacts(:jordan), kind: "note", body: "b" * 100_001)
    assert_not a.valid?
    assert a.errors[:body].any?

    c_custom = Contact.new(first_name: "Ok", custom_fields: { referral_source: "x" * 100_001 })
    assert_not c_custom.valid?
    assert c_custom.errors[:custom_referral_source].any?
  end

  test "a contact with notes longer than the limit, saved earlier, can still be archived and edited elsewhere" do
    contact = contacts(:jordan)
    contact.update_columns(notes: "x" * (ApplicationRecord::LONG_TEXT_MAX + 1))
    contact.reload

    assert contact.update(title: "Buyer")
    contact.archive!
    assert_not contact.reload.update(notes: "y" * (ApplicationRecord::LONG_TEXT_MAX + 1))
  end
end
