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
end
