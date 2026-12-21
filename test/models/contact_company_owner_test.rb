require "test_helper"

# An optional owner on contacts and companies: the rule deals and tasks follow
# (no deactivated member), and the owner as a list column, sort, filter and group.
class ContactCompanyOwnerTest < ActiveSupport::TestCase
  test "the owner is optional, must exist and must be active" do
    [ Contact.new(first_name: "Ada"), Company.new(name: "Ada Works") ].each do |record|
      assert record.valid?, record.errors.full_messages.to_sentence
      assert_nil record.owner

      record.owner = users(:member)
      assert record.valid?

      record.owner_id = 0
      assert_not record.valid?
      assert_includes record.errors[:owner], "must exist"

      record.owner = users(:deactivated_member)
      assert_not record.valid?
      assert_equal [ "is deactivated" ], record.errors[:owner]
    end
  end

  test "a record whose owner was deactivated later keeps them through other edits" do
    contact = Contact.create!(first_name: "Ada", owner: users(:member))
    users(:member).update_columns(deactivated_at: Time.current)

    contact.reload.update!(title: "Founder")
    assert_equal users(:member), contact.reload.owner
  end

  test "owner_id is part of the record's hash and its event payload" do
    contact = Contact.create!(first_name: "Ada", owner: users(:member))
    assert_equal users(:member).id, contact.to_cli_hash[:owner_id]
    event = DomainEvent.where(event_type: "contact.created", subject_id: contact.id).last
    assert_equal users(:member).id, event.payload["owner_id"]

    contact.update!(owner: users(:owner))
    event = DomainEvent.where(event_type: "contact.updated", subject_id: contact.id).last
    assert_includes event.payload["changed_fields"], "owner_id"

    company = Company.create!(name: "Ada Works")
    assert_nil DomainEvent.where(event_type: "company.created", subject_id: company.id).last.payload.fetch("owner_id")
  end

  test "lists sort by the owner's name with unowned records first ascending" do
    a = Contact.create!(first_name: "Zed", owner: users(:owner))
    b = Contact.create!(first_name: "Amy", owner: users(:member))
    c = Contact.create!(first_name: "Nobody")
    ids = Contact.where(id: [ a, b, c ].map(&:id)).sorted_by("owner", "asc").map(&:id)
    names = [ users(:owner), users(:member) ].sort_by(&:name)
    expected = [ c.id ] + names.map { |u| u == users(:owner) ? a.id : b.id }
    assert_equal expected, ids

    co = Company.create!(name: "Zeta", owner: users(:member))
    cn = Company.create!(name: "Alpha")
    assert_equal [ co.id, cn.id ], Company.where(id: [ co, cn ].map(&:id)).sorted_by("owner", "desc").map(&:id)
  end

  test "the owner filter takes @me, a member's name, is empty and is present" do
    mine = Contact.create!(first_name: "Mine", owner: users(:owner))
    theirs = Contact.create!(first_name: "Theirs", owner: users(:member))
    none = Contact.create!(first_name: "None")
    scope = Contact.where(id: [ mine, theirs, none ].map(&:id))
    run = ->(op, value = nil) do
      filter = { "field" => "owner", "op" => op, "value" => value }.compact
      Rapport::Views::Query.new(record_type: "Contact", base_scope: scope, filters: [ filter ], user: users(:owner)).relation.pluck(:id).sort
    end

    assert_equal [ mine.id ], run.call("eq", "@me")
    assert_equal [ theirs.id, none.id ].sort, run.call("not_eq", "@me")
    assert_equal [ theirs.id ], run.call("eq", users(:member).name)
    assert_equal [ none.id ], run.call("is_empty")
    assert_equal [ mine.id, theirs.id ].sort, run.call("is_present")

    assert_equal :member, Rapport::Views::FieldTypes.kind_for("Company", "owner")
    assert_equal [ "Me", "@me" ], Rapport::Views::FieldTypes.options_for("Company", "owner").first
    assert_nil Rapport::Views::Tokens.error("Company", "owner", "eq", "@me")
    assert_equal "Owner is me", Rapport::Views::Query.filter_phrase("Contact", { "field" => "owner", "op" => "eq", "value" => "@me" })
  end

  test "owner is a column the chooser offers, a sort and a grouping" do
    %w[Contact Company].each do |type|
      assert Rapport::Views::Query.valid_column?(type, "owner")
      assert Rapport::Views::Query.valid_sort_field?(type, "owner")
      assert Rapport::Views::Grouping.valid?(type, "owner")
      choice = Rapport::Views::Columns.ordered_choices(type, Rapport::Views::Columns.default_for(type)).find { |c| c.key == "owner" }
      assert_equal "Owner", choice.label
    end
  end

  test "a contact's owner does not change who owns its deals and tasks" do
    contact = Contact.create!(first_name: "Ada", owner: users(:member))
    deal = Rapport::Records.create("deal", { "name" => "Ada's order", "contact_id" => contact.id }, actor: users(:owner))
    task = Rapport::Records.create("task", { "title" => "Call Ada", "due_on" => Date.current.iso8601,
                                             "subject_type" => "Contact", "subject_id" => contact.id }, actor: users(:owner))
    assert_equal users(:owner).id, deal[:owner_id]
    assert_equal users(:owner).id, task[:owner_id]
  end
end
