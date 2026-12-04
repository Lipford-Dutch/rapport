require "test_helper"

class NeedsAttentionControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "lists overdue and due-today tasks and deals with no next task" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get needs_attention_path
      assert_response :success
      assert_select "#task_401 .chip--overdue"
      assert_select "#task_402 .chip--attention", "Today"
      assert_select "#task_405", 0
      assert_select "a.table__name", text: "Harbor catalog project"
      assert_select "a.table__name", text: "Northstar renewal", count: 0
      assert_select ".nav a[aria-current='page'] .nav__count--attention", "3"
    end
  end

  test "the sidebar has Needs attention, Deals and Tasks with counts and shortcuts" do
    get deals_path
    assert_select ".nav a", text: /Needs attention/
    assert_select ".nav a[aria-current='page']", text: /Deals\s*2/
    assert_select ".nav a", text: /Tasks\s*4/
    routes = JSON.parse(css_select("body").first["data-shortcuts-routes-value"])
    assert_equal "/attention", routes["g a"]
    assert_equal "/deals", routes["g d"]
    assert_equal "/tasks", routes["g t"]
    assert_equal "/deals/new", routes["c"]
  end
end
