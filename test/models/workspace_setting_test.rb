require "test_helper"

class WorkspaceSettingTest < ActiveSupport::TestCase
  test "get returns the default until a value is set" do
    assert_nil WorkspaceSetting.get("business_name")
    assert_equal "USD", WorkspaceSetting.get("currency", "USD")

    WorkspaceSetting.set("currency", "EUR")
    assert_equal "EUR", WorkspaceSetting.get("currency", "USD")
  end

  test "set replaces the value and keeps one row per key" do
    WorkspaceSetting.set("business_name", "Harbor Books")
    WorkspaceSetting.set("business_name", "Harbor Books & Tea")

    assert_equal "Harbor Books & Tea", WorkspaceSetting.get("business_name")
    assert_equal 1, WorkspaceSetting.where(key: "business_name").count
  end

  test "a blank value reads as the default" do
    WorkspaceSetting.set("business_name", "Harbor Books")
    WorkspaceSetting.set("business_name", nil)

    assert_equal "none", WorkspaceSetting.get("business_name", "none")
  end

  test "keys are short lowercase names and values are bounded" do
    assert_raises(ActiveRecord::RecordInvalid) { WorkspaceSetting.set("Business Name", "x") }
    assert_raises(ActiveRecord::RecordInvalid) { WorkspaceSetting.set("notes", "x" * (WorkspaceSetting::MAX_VALUE_LENGTH + 1)) }
  end
end
