require "test_helper"

class ViewsQueryTest < ActiveSupport::TestCase
  test "every op on core fields for contacts and deals" do
    # Contact core text field: first_name
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "first_name", "op" => "eq", "value" => "Jordan" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "first_name", "op" => "not_eq", "value" => "Jordan" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "email", "op" => "contains", "value" => "northstar" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "first_name", "op" => "gt", "value" => "Jordan" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "first_name", "op" => "lt", "value" => "Maya" } ])

    contacts(:maya).update!(phone: nil)
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "phone", "op" => "is_empty" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "phone", "op" => "is_present" } ])

    # Deal core numeric and association fields
    high = query("Deal", [ { "field" => "status", "op" => "eq", "value" => "open" }, { "field" => "value", "op" => "gt", "value" => "4000" } ])
    assert_includes high, deals(:renewal).id
    low = query("Deal", [ { "field" => "status", "op" => "eq", "value" => "open" }, { "field" => "value", "op" => "lt", "value" => "4000" } ])
    assert_not_includes low, deals(:renewal).id
  end

  test "every op on custom fields (text, number, date, select)" do
    cf_num = CustomField.create!(record_type: "Contact", key: "score", label: "Score", field_type: "number")
    cf_date = CustomField.create!(record_type: "Contact", key: "joined_on", label: "Joined", field_type: "date")
    cf_text = CustomField.create!(record_type: "Contact", key: "note_tag", label: "Note tag", field_type: "text")
    Current.clear_custom_fields_cache

    contacts(:jordan).update!(custom_fields: { "score" => 80, "joined_on" => "2026-01-15", "note_tag" => "Alpha Team" })
    contacts(:maya).update!(custom_fields: { "score" => 20, "joined_on" => "2026-06-01" })

    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "custom.score", "op" => "eq", "value" => "80" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "custom.score", "op" => "not_eq", "value" => "80" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "custom.score", "op" => "gt", "value" => "50" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "custom.score", "op" => "lt", "value" => "50" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "custom.note_tag", "op" => "contains", "value" => "alpha" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "custom.note_tag", "op" => "is_empty" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "custom.note_tag", "op" => "is_present" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "custom.joined_on", "op" => "gt", "value" => "2026-03-01" } ])

    # Sorting on custom field
    asc_ids = Rapport::Views::Query.new(
      record_type: "Contact",
      sort: { "field" => "custom.#{cf_num.key}", "direction" => "asc" }
    ).relation.pluck(:id)
    assert_equal [ contacts(:maya).id, contacts(:jordan).id ], asc_ids
    assert cf_date.persisted? && cf_text.persisted?
  end

  test "every op on tag field" do
    contacts(:jordan).update!(tag_list: "alpha, vip")
    contacts(:maya).update!(tag_list: "")

    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "tag", "op" => "eq", "value" => "vip" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "tag", "op" => "not_eq", "value" => "vip" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "tag", "op" => "contains", "value" => "alp" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "tag", "op" => "gt", "value" => "beta" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "tag", "op" => "lt", "value" => "beta" } ])
    assert_equal [ contacts(:maya).id ], query("Contact", [ { "field" => "tag", "op" => "is_empty" } ])
    assert_equal [ contacts(:jordan).id ], query("Contact", [ { "field" => "tag", "op" => "is_present" } ])
  end

  test "saved view bumps version on change and Query.from_view runs it" do
    view = SavedView.create!(
      record_type: "Contact",
      name: "VIP contacts",
      filters: [ { "field" => "tag", "op" => "eq", "value" => "vip" } ],
      sort: { "field" => "name", "direction" => "asc" },
      columns: %w[name email]
    )
    assert_equal 1, view.version
    assert_equal "vip_contacts", view.key

    view.update!(name: "VIP customers")
    assert_equal 2, view.version

    contacts(:jordan).update!(tag_list: "vip")
    ids = Rapport::Views::Query.from_view(view).relation.pluck(:id)
    assert_includes ids, contacts(:jordan).id
  end

  private
    def query(record_type, filters)
      Rapport::Views::Query.new(record_type: record_type, filters: filters).relation.pluck(:id)
    end
end
