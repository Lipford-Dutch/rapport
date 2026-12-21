require "test_helper"

# Filters whose values hold LIKE wildcards, point at a missing association, or
# make no sense for their field.
class ViewsFilterValuesTest < ActiveSupport::TestCase
  test "contains on a core text field treats %, _ and backslash as text" do
    odd = Contact.create!(first_name: "50% off_deal", last_name: "C:\\temp", email: "pct@example.com")
    Contact.create!(first_name: "500 offXdeal", last_name: "C:temp", email: "plain@example.com")

    assert_equal [ odd.id ], query("Contact", "first_name", "contains", "50%")
    assert_equal [ odd.id ], query("Contact", "first_name", "contains", "off_")
    assert_equal [ odd.id ], query("Contact", "last_name", "contains", "c:\\")
  end

  test "contains on an association column treats %, _ and backslash as text" do
    odd = Company.create!(name: "50% off_co \\ ltd")
    plain = Company.create!(name: "500 offXco ltd")
    a = Contact.create!(first_name: "Odd", company: odd)
    Contact.create!(first_name: "Plain", company: plain)

    assert_equal [ a.id ], query("Contact", "company", "contains", "50%")
    assert_equal [ a.id ], query("Contact", "company", "contains", "off_")
    assert_equal [ a.id ], query("Contact", "company", "contains", "\\")
  end

  test "contains on tags, custom fields and deal contact names treats backslash as text" do
    CustomField.create!(record_type: "Contact", key: "path_note", label: "Path note", field_type: "text")
    Current.clear_custom_fields_cache
    contacts(:jordan).update!(last_name: "A\\B", tag_list: "a\\b", custom_fields: { "path_note" => "a\\b" })
    contacts(:maya).update!(last_name: "AB", tag_list: "ab", custom_fields: { "path_note" => "ab" })

    assert_equal [ contacts(:jordan).id ], query("Contact", "tag", "contains", "a\\")
    assert_equal [ contacts(:jordan).id ], query("Contact", "custom.path_note", "contains", "a\\")
    deal_ids = query("Deal", "contact", "contains", "a\\b")
    assert_equal Deal.active.where(contact: contacts(:jordan)).pluck(:id).sort, deal_ids.sort
  end

  test "contact is empty and is not include deals with no contact" do
    lone = Deal.create!(name: "No contact", pipeline: pipelines(:default), stage: stages(:lead), owner: users(:owner), contact: contacts(:maya))
    lone.update_columns(contact_id: nil) # as erasing its contact leaves it

    assert_includes query("Deal", "contact", "is_empty"), lone.id
    assert_not_includes query("Deal", "contact", "is_present"), lone.id
    assert_includes query("Deal", "contact", "not_eq", "Jordan Ellis"), lone.id
    assert_not_includes query("Deal", "contact", "eq", "Jordan Ellis"), lone.id
  end

  test "every association filter keeps deals and contacts that have none" do
    lone = Deal.create!(name: "No company", pipeline: pipelines(:default), stage: stages(:lead), owner: users(:owner), contact: contacts(:maya))
    lone.update_columns(company_id: nil)
    solo = Contact.create!(first_name: "Solo")

    assert_includes query("Deal", "company", "is_empty"), lone.id
    assert_includes query("Deal", "company", "not_eq", "Northstar Supply"), lone.id
    assert_includes query("Contact", "company", "is_empty"), solo.id
    assert_includes query("Contact", "company", "not_eq", "Northstar Supply"), solo.id
  end

  test "a value that makes no sense for its field matches nothing and says which filter" do
    CustomField.create!(record_type: "Deal", key: "score", label: "Score", field_type: "number")
    CustomField.create!(record_type: "Deal", key: "due", label: "Due", field_type: "date")
    Current.clear_custom_fields_cache

    {
      [ "value", "gt", "abc" ] => "Value is greater than abc: abc is not a number",
      [ "value", "eq", "12x" ] => "Value is 12x: 12x is not a number",
      [ "expected_close_on", "lt", "soon" ] => "Expected close is less than soon: soon is not a date (use YYYY-MM-DD)",
      [ "created_at", "gt", "last week" ] => "Created is greater than last week: last week is not a date (use YYYY-MM-DD)",
      [ "custom.score", "lt", "lots" ] => "Score is less than lots: lots is not a number",
      [ "custom.due", "eq", "2026-13-40" ] => "Due is 2026-13-40: 2026-13-40 is not a date (use YYYY-MM-DD)"
    }.each do |(field, op, value), note|
      q = Rapport::Views::Query.new(record_type: "Deal", filters: [ { "field" => field, "op" => op, "value" => value } ])
      assert_empty q.relation.pluck(:id), "#{field} #{op} #{value}"
      assert_equal [ "#{note}, so this filter matches nothing" ], q.notes
    end
  end

  test "sensible values carry no note" do
    [ [ "value", "gt", "1,000" ], [ "value", "lt", "-5.5" ], [ "expected_close_on", "eq", "2026-06-01" ],
      [ "created_at", "gt", "2026-01-01 10:00" ], [ "value", "contains", "abc" ], [ "name", "gt", "abc" ] ].each do |field, op, value|
      q = Rapport::Views::Query.new(record_type: "Deal", filters: [ { "field" => field, "op" => op, "value" => value } ])
      q.relation.load
      assert_empty q.notes, "#{field} #{op} #{value}"
    end
  end

  private
    def query(record_type, field, op, value = nil)
      filter = { "field" => field, "op" => op }
      filter["value"] = value unless value.nil?
      Rapport::Views::Query.new(record_type: record_type, filters: [ filter ]).relation.pluck(:id)
    end
end
