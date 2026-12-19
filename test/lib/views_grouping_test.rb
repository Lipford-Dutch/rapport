require "test_helper"

# group_by on a saved view: order, groups, and counts and totals over the whole list.
class ViewsGroupingTest < ActiveSupport::TestCase
  Grouping = Rapport::Views::Grouping

  def pipeline_deals
    Deal.active.where(pipeline_id: 1).includes(:stage, :owner).sorted_by("value", "desc")
  end

  test "deals grouped by stage follow the stage order, with a count and value total each" do
    grouping = Grouping.for("Deal", "stage")
    scope = grouping.order(pipeline_deals)
    groups = grouping.groups(scope, scope)

    assert_equal [ 11, 12, 13 ], groups.map(&:key)
    assert_equal [ [ 303 ], [ 301 ], [ 302 ] ], groups.map { |g| g.records.map(&:id) }
    assert_equal [ 1, 1, 1 ], groups.map(&:count)
    assert_equal [ BigDecimal("900"), BigDecimal("4200"), BigDecimal("1250.5") ], groups.map(&:total)
  end

  test "counts and totals cover the whole list when only one page is shown" do
    grouping = Grouping.for("Deal", "owner")
    scope = grouping.order(pipeline_deals)
    page = scope.limit(1)
    groups = grouping.groups(scope, page)

    assert_equal 1, groups.size
    owner_one = groups.first
    assert_equal 1, owner_one.key
    assert_equal 2, owner_one.count, "Alex owns 301 and 303 in this pipeline"
    assert_equal BigDecimal("5100"), owner_one.total
    assert_equal [ 301 ], owner_one.records.map(&:id), "within a group the view's own sort applies"
  end

  test "an empty value is one None group at the end" do
    grouping = Grouping.for("Deal", "custom.deal_priority")
    scope = grouping.order(pipeline_deals)
    groups = grouping.groups(scope, scope)

    assert_equal [ "High", nil ], groups.map(&:key)
    assert_equal [ 1, 2 ], groups.map(&:count)
  end

  test "contacts group without totals" do
    grouping = Grouping.for("Contact", "company")
    scope = grouping.order(Contact.active.sorted_by("name"))
    groups = grouping.groups(scope, scope)
    assert(groups.all? { |g| g.total.nil? })
    assert_equal Contact.active.count, groups.sum(&:count)
  end

  test "valid fields, options and a retired field" do
    assert Grouping.valid?("Deal", "stage")
    assert Grouping.valid?("Deal", "custom.deal_priority")
    assert Grouping.valid?("Contact", "custom.account_tier")
    assert_not Grouping.valid?("Deal", "value")
    assert_not Grouping.valid?("Company", "stage")
    assert_not Grouping.valid?("Deal", "custom.nope")
    assert_includes Grouping.options_for("Deal"), [ "Stage", "stage" ]

    assert_nil Grouping.for("Deal", nil)
    assert_nil Grouping.for("Contact", "custom.legacy_code"), "legacy_code is retired"
  end

  test "a saved view validates and normalizes group_by" do
    view = SavedView.new(shared: true, record_type: "Deal", name: "By priority", group_by: "custom:deal_priority")
    assert view.valid?, view.errors.full_messages.to_sentence
    assert_equal "custom.deal_priority", view.group_by

    view.group_by = "value"
    assert_not view.valid?
    assert_match "unknown field", view.errors[:group_by].join

    view.group_by = ""
    assert view.valid?
    assert_nil view.group_by
  end

  test "duplicating a view copies its filters, sort, columns and grouping under a new key" do
    view = SavedView.create!(shared: true, record_type: "Deal", name: "Open by stage", group_by: "stage",
      filters: [ { "field" => "status", "op" => "eq", "value" => "open" } ], sort: { "field" => "value", "direction" => "desc" }, columns: %w[status])
    copy = view.duplicate
    copy.update!(created_by: users(:member))

    assert_equal "Open by stage (copy)", copy.name
    assert_not_equal view.key, copy.key
    assert_equal view.filters, copy.filters
    assert_equal view.sort, copy.sort
    assert_equal view.columns, copy.columns
    assert_equal "stage", copy.group_by
    assert_nil copy.pack_name
  end

  test "grouped deal total sums equal-value deals when filtered by tag" do
    first_deal = Deal.create!(name: "Equal A", pipeline: pipelines(:default), stage: stages(:lead), owner: users(:owner), contact: contacts(:jordan), value: 500, tag_list: "vip")
    second_deal = Deal.create!(name: "Equal B", pipeline: pipelines(:default), stage: stages(:lead), owner: users(:owner), contact: contacts(:maya), value: 500, tag_list: "vip")

    base = Deal.where(id: [ first_deal.id, second_deal.id ])
    filtered = Rapport::Views::Query.new(
      record_type: "Deal",
      base_scope: base,
      filters: [ { "field" => "tag", "op" => "eq", "value" => "vip" } ]
    ).relation

    grouping = Grouping.for("Deal", "stage")
    scope = grouping.order(filtered)
    groups = grouping.groups(scope, scope)

    assert_equal 1, groups.size
    assert_equal 2, groups.first.count
    assert_equal BigDecimal("1000"), groups.first.total
  end
end
