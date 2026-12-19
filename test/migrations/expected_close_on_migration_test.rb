require "test_helper"
require Rails.root.join("db/migrate/20261210100000_add_expected_close_on_to_deals")
require Rails.root.join("db/migrate/20261210100100_create_deal_stage_changes")

# The two migrations that move existing installs' data, run on this worker's
# database inside the test's transaction, which rolls them back.
class ExpectedCloseOnMigrationTest < ActiveSupport::TestCase
  setup { migrate AddExpectedCloseOnToDeals, :down }
  teardown { Deal.reset_column_information }

  def migrate(migration, direction)
    ActiveRecord::Migration.suppress_messages { migration.new.migrate(direction) }
    Deal.reset_column_information
  end

  # What v0.2.2's general pack installed.
  def legacy_field(type: "date", **attrs)
    CustomField.where(record_type: "Deal", key: "expected_close_on").delete_all
    CustomField.insert!({ record_type: "Deal", key: "expected_close_on", label: "Expected close", field_type: type,
      options: [], position: 5, pack_name: "general", created_at: Time.current, updated_at: Time.current, **attrs })
  end

  def legacy_value(deal, value)
    deal.update_columns(custom_values: deal.custom_values.merge("expected_close_on" => value))
  end

  def legacy_view
    SavedView.insert!({ shared: true, record_type: "Deal", key: "closing", name: "Closing", created_at: Time.current, updated_at: Time.current,
      columns: %w[name custom.expected_close_on value], group_by: "custom.expected_close_on",
      sort: { "field" => "custom:expected_close_on", "direction" => "asc" },
      filters: [ { "field" => "custom.expected_close_on", "op" => "lt", "value" => "@today+7" }, { "field" => "status", "op" => "eq", "value" => "open" } ] })
  end

  test "values move to the column without touching the deal, views follow, and the old field goes" do
    legacy_field
    legacy_value(deals(:renewal), "2026-06-30")
    legacy_value(deals(:spring_order), "")
    legacy_view
    stamps = Deal.order(:id).pluck(:updated_at)

    migrate AddExpectedCloseOnToDeals, :up

    assert_equal Date.new(2026, 6, 30), deals(:renewal).reload.expected_close_on
    assert_equal({ "deal_priority" => "High" }, deals(:renewal).custom_values)
    assert_nil deals(:spring_order).reload.expected_close_on
    assert_empty deals(:spring_order).custom_values
    assert_equal stamps, Deal.order(:id).pluck(:updated_at)
    assert_not CustomField.exists?(record_type: "Deal", key: "expected_close_on")

    view = SavedView.find_by!(key: "closing")
    assert_equal %w[name expected_close_on value], view.columns
    assert_equal [ "expected_close_on", "expected_close_on" ], [ view.sort["field"], view.group_by ]
    assert_equal %w[expected_close_on status], view.filters.map { |f| f["field"] }
    assert view.valid?, view.errors.full_messages.to_sentence
  end

  test "an install without the field, and a retired field, migrate too" do
    migrate AddExpectedCloseOnToDeals, :up
    assert_nil deals(:renewal).reload.expected_close_on

    migrate AddExpectedCloseOnToDeals, :down
    legacy_field(retired_at: Time.current)
    legacy_value(deals(:renewal), "2026-07-01")
    migrate AddExpectedCloseOnToDeals, :up
    assert_equal Date.new(2026, 7, 1), deals(:renewal).reload.expected_close_on
  end

  test "a value that is no date is kept, with its field retired" do
    legacy_field
    legacy_value(deals(:renewal), "2026-06-30")
    legacy_value(deals(:pilot), "end of June")
    migrate AddExpectedCloseOnToDeals, :up

    assert_equal Date.new(2026, 6, 30), deals(:renewal).reload.expected_close_on
    assert_equal "end of June", deals(:pilot).reload.custom_values["expected_close_on"]
    assert CustomField.find_by!(record_type: "Deal", key: "expected_close_on").retired?
  end

  test "somebody's own field of another type under that key is left alone" do
    legacy_field(type: "text", pack_name: nil)
    legacy_value(deals(:renewal), "2026-06-30")
    legacy_view
    migrate AddExpectedCloseOnToDeals, :up

    assert_nil deals(:renewal).reload.expected_close_on
    assert_equal "2026-06-30", deals(:renewal).custom_values["expected_close_on"]
    assert CustomField.find_by!(record_type: "Deal", key: "expected_close_on").active?
    assert_includes SavedView.find_by!(key: "closing").columns, "custom.expected_close_on"
  end

  test "rolling back puts the values, the field and the views back" do
    legacy_field
    legacy_value(deals(:renewal), "2026-06-30")
    legacy_view
    migrate AddExpectedCloseOnToDeals, :up
    migrate AddExpectedCloseOnToDeals, :down

    assert_equal "2026-06-30", deals(:renewal).reload.custom_values["expected_close_on"]
    assert_equal "date", CustomField.find_by!(record_type: "Deal", key: "expected_close_on").field_type
    assert_includes SavedView.find_by!(key: "closing").columns, "custom.expected_close_on"
  end
end

class DealStageChangesMigrationTest < ActiveSupport::TestCase
  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { CreateDealStageChanges.new.migrate(direction) }
  end

  test "deals already there start their history at their stage, from their last move or when they were made" do
    moved = deals(:renewal)
    moved.activities.create!(kind: "note", body: "Moved from Lead to Qualified", system_entry: true, occurred_at: Time.utc(2026, 1, 20, 9))
    moved.activities.create!(kind: "note", body: "Moved from my desk", occurred_at: Time.utc(2026, 1, 25, 9), user: users(:owner))
    migrate(:down)
    migrate(:up)
    DealStageChange.reset_column_information

    assert_equal Deal.count, DealStageChange.count
    row = DealStageChange.find_by!(deal_id: moved.id)
    assert_equal [ nil, 12, nil, Time.utc(2026, 1, 20, 9) ], [ row.from_stage_id, row.to_stage_id, row.changed_by_id, row.changed_at ]
    assert_equal deals(:long_deal).created_at, DealStageChange.find_by!(deal_id: deals(:long_deal).id).changed_at
  end

  # SQLite changes a column by copying the table and dropping the old one; an
  # ON DELETE CASCADE from deals would take every row of history with it.
  test "a later migration that rebuilds the deals table keeps the history" do
    deals(:renewal).move_to!(stages(:proposal), by: users(:owner))
    assert_no_difference -> { DealStageChange.count } do
      ActiveRecord::Migration.suppress_messages do
        Class.new(ActiveRecord::Migration[8.1]) { def up = change_column(:deals, :lost_reason, :string, limit: 300) }.new.migrate(:up)
      end
    end
  end
end
