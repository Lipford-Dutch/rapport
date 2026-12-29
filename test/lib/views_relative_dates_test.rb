require "test_helper"

# @today-N and @today+N on date fields, and last_activity_at as a filter field.
class ViewsRelativeDatesTest < ActiveSupport::TestCase
  Query = Rapport::Views::Query
  Tokens = Rapport::Views::Tokens

  def ids_for(record_type, filters, base: nil)
    model = Query.model_for(record_type)
    Query.new(record_type: record_type, base_scope: base || model.all, filters: filters, user: users(:owner)).relation.pluck(:id).sort
  end

  test "offsets parse, phrase and resolve to a date" do
    travel_to Time.zone.local(2026, 2, 10, 12, 0) do
      assert Tokens.today?("@today")
      assert Tokens.today?("@today-3")
      assert Tokens.today?(" @today+30 ")
      assert_not Tokens.today?("@today-")
      assert_not Tokens.today?("@todayx")
      assert Tokens.malformed_today?("@today-x")
      assert_not Tokens.malformed_today?("@today+7")

      assert_equal Date.new(2026, 2, 7), Tokens.date("@today-3")
      assert_equal Date.new(2026, 2, 17), Tokens.date("@today+7")
      assert_equal "today", Tokens.phrase("@today")
      assert_equal "1 day ago", Tokens.phrase("@today-1")
      assert_equal "3 days ago", Tokens.phrase("@today-3")
      assert_equal "in 7 days", Tokens.phrase("@today+7")
    end
  end

  test "last activity before a few days ago finds records nobody has touched" do
    # jordan: 2026-01-18; deal 301: 2026-01-21.
    travel_to Time.zone.local(2026, 1, 24, 9, 0) do
      assert_equal [ 201 ], ids_for("Contact", [ { "field" => "last_activity_at", "op" => "lt", "value" => "@today-3" } ])
      assert_empty ids_for("Deal", [ { "field" => "last_activity_at", "op" => "lt", "value" => "@today-3" } ])
      assert_equal [ 301 ], ids_for("Deal", [ { "field" => "last_activity_at", "op" => "eq", "value" => "@today-3" } ])
      assert_equal [ 301 ], ids_for("Deal", [ { "field" => "last_activity_at", "op" => "gt", "value" => "@today-4" } ])
    end
  end

  test "an offset works on a custom date field" do
    # jordan's renewal_date is 2026-06-15.
    travel_to Time.zone.local(2026, 6, 10, 9, 0) do
      assert_includes ids_for("Contact", [ { "field" => "custom.renewal_date", "op" => "eq", "value" => "@today+5" } ]), 201
      assert_not_includes ids_for("Contact", [ { "field" => "custom.renewal_date", "op" => "lt", "value" => "@today+5" } ]), 201
    end
  end

  test "a malformed or misplaced offset is refused, and matches nothing if it reaches a list" do
    assert_match "is not a date token", Tokens.error("Deal", "closed_at", "lt", "@today-x")
    assert_match "works only on date fields", Tokens.error("Deal", "name", "eq", "@today-3")
    assert_match "works only with", Tokens.error("Deal", "closed_at", "contains", "@today+1")
    assert_nil Tokens.error("Deal", "last_activity_at", "lt", "@today-3")

    view = SavedView.new(record_type: "Deal", name: "Bad offset", filters: [ { "field" => "closed_at", "op" => "lt", "value" => "@today-x" } ])
    assert_not view.valid?
    assert_match "is not a date token", view.errors[:filters].join

    assert_empty ids_for("Deal", [ { "field" => "closed_at", "op" => "lt", "value" => "@today-x" } ])
  end

  test "filter phrases read as days" do
    assert_equal "Last activity is before 3 days ago",
      Query.filter_phrase("Deal", { "field" => "last_activity_at", "op" => "lt", "value" => "@today-3" })
    assert_equal "Closed is after 30 days ago",
      Query.filter_phrase("Deal", { "field" => "closed_at", "op" => "gt", "value" => "@today-30" })
    assert_equal "Created is in 7 days",
      Query.filter_phrase("Contact", { "field" => "created_at", "op" => "eq", "value" => "@today+7" })
  end

  test "last activity is a filter field, sort field and optional column on each record type" do
    SavedView::RECORD_TYPES.each do |type|
      assert Query.valid_filter_field?(type, "last_activity_at"), type
      assert Query.valid_sort_field?(type, "last_activity_at"), type
      assert Query.valid_column?(type, "last_activity_at"), type
      assert_not_includes Rapport::Views::Columns.default_for(type), "last_activity_at"
    end
  end
end
