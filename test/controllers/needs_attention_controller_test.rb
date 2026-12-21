require "test_helper"

class NeedsAttentionControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "lists overdue and due-today tasks, coming up tasks, and deals with no next task" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get needs_attention_path(owner: "team")
      assert_response :success
      assert_select "#task_401 .chip--overdue"
      assert_select "#task_401 time", 0, "overdue row on Today shows chip only, not a second date"
      assert_select "#task_402 .chip--attention", "Today"
      assert_select "#task_402 time", 0, "due-today row on Today shows chip only, not a second date"
      assert_select "#coming_up #task_405"
      assert_select "#coming_up #task_405 time"
      assert_select "#task_404", 0
      assert_select "a.table__name", text: "Harbor catalog project"
      assert_select "a.table__name", text: "Northstar renewal", count: 0
      assert_select ".nav a[aria-current='page'] .nav__count--attention", "1"
    end
  end

  test "the sidebar has Today, Deals and Tasks with counts and shortcuts" do
    get deals_path
    assert_select ".nav a", text: /Today/
    assert_select ".nav a[aria-current='page']", text: /Deals\s*2/
    assert_select ".nav a", text: /Tasks\s*1/
    routes = JSON.parse(css_select("body").first["data-shortcut-routes"])
    assert_equal "/attention", routes["g a"]
    assert_equal "/deals", routes["g d"]
    assert_equal "/tasks", routes["g t"]
    assert_equal "/deals/new", routes["c"]
  end

  test "Today shows the summary strip, rotting deals and recent team activity" do
    stages(:qualified).update!(rotting_days: 5)
    travel_to Time.utc(2026, 2, 10, 12) do
      get needs_attention_path(owner: "team")
      assert_response :success
      assert_select "h1", "Today"
      assert_select "[data-metric='open-value']", "$19,200.00"
      assert_select "[data-metric='due-tasks']", "2"
      assert_select "[data-metric='rotting']", "1"
      assert_select ".report-metric--attention [data-metric='rotting']"

      assert_select "#rotting-deals tr.table__row--clickable", 1
      assert_select "#rotting-deals a.table__name", "Northstar renewal"
      assert_select "#rotting-deals td[data-label='Days idle']", "20"
      assert_select "#rotting-deals .chip--rot", "Rotting · 20d"

      assert_select "#taskless-deals a.table__name", "Harbor catalog project"

      assert_select ".today-activity .activity", Activity.where(system_entry: false).count.clamp(0, 10)
      assert_select ".today-activity .activity__body", text: "Marked as won", count: 0
      assert_select ".today-activity a", text: "Northstar renewal"
      assert_select ".today-caught-up", 0
    end
  end

  test "Today counts deals won this month" do
    travel_to Time.utc(2026, 1, 30, 12) do
      get needs_attention_path
      assert_select "[data-metric='won-value']", "$1,250.50"
    end
    travel_to Time.utc(2026, 2, 10, 12) do
      get needs_attention_path
      assert_select "[data-metric='won-value']", "$0.00"
    end
  end

  test "Today has no rotting section when nothing rots, and a calm empty state when all is done" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get needs_attention_path
      assert_select "#rotting-deals", 0
      assert_select ".report-metric--attention [data-metric='rotting']", 0

      Task.open.update_all(due_on: Date.new(2026, 3, 1))
      Task.create!(title: "Plan the catalog", due_on: Date.new(2026, 3, 2), owner: users(:member), subject: deals(:long_deal))
      get needs_attention_path
      assert_select ".today-caught-up", text: /You are caught up/
      assert_select "#taskless-deals", 0
      assert_select "#attention-tasks-heading", 0
      assert_select ".today-activity"
    end
  end

  test "Today opens on one's own work, with the team's a click away" do
    stages(:qualified).update!(rotting_days: 5)
    travel_to Time.utc(2026, 2, 10, 12) do
      get root_path
      assert_select "h1", "Today"
      assert_select "nav[aria-label='Whose work to show'] a[aria-current='page']", "Mine"
      assert_select "#task_402"
      assert_select "#task_401", 0
      assert_select "#rotting-deals", 0
      assert_select "[data-metric='open-value']", "$15,000.00"
      assert_select "a[href=?]", needs_attention_path(owner: "team"), text: "Team"

      get needs_attention_path(owner: [ "nonsense" ])
      assert_select "#task_401", 0
    end
  end

  test "the badge counts one's own due tasks and rotting deals, and matches the tiles" do
    stages(:qualified).update!(rotting_days: 5)
    sign_in_as(users(:owner))
    travel_to Time.utc(2026, 2, 10, 12) do
      get needs_attention_path
      assert_select "[data-metric='due-tasks']", "1"
      assert_select "[data-metric='rotting']", "1"
      assert_select "#nav_count_attention.nav__count--attention", "2"

      # A deal with no next task is on the page but raises no alarm.
      Task.open.update_all(due_on: Date.new(2026, 3, 1))
      stages(:qualified).update!(rotting_days: nil)
      deals(:renewal).tasks.delete_all
      get needs_attention_path
      assert_select "#taskless-deals a.table__name", "Northstar renewal"
      assert_select "#nav_count_attention:not(.nav__count--attention)", "0"
    end
  end

  test "deals with no next task stop at ten, with a page for them all" do
    12.times { |n| Deal.create!(name: "Quiet #{n}", contact: contacts(:jordan), owner: users(:member), stage: stages(:lead)) }
    get needs_attention_path
    assert_select "#taskless-deals tbody tr", 10
    assert_select "a[href=?]", deals_without_next_task_path(owner: "mine"), text: "View all 13 deals with no next task"

    get deals_without_next_task_path(owner: "mine")
    assert_response :success
    assert_select "#taskless-deals tbody tr", 13
    sign_in_as(users(:owner))
    get deals_without_next_task_path
    assert_select "#taskless-deals", 0
  end

  test "fresh install shows getting-started panel and never says You are caught up" do
    Task.delete_all
    Activity.delete_all
    Deal.delete_all
    Contact.delete_all
    ApiToken.delete_all
    users(:member).update!(deactivated_at: Time.current)

    sign_in_as(users(:owner))
    get today_path
    assert_response :success
    assert_select "#getting_started"
    assert_select "#getting_started .getting-started__progress", "0 of 4 done"
    assert_select "#getting_started [data-step='teammate']"
    assert_select ".today-caught-up", 0

    patch dismiss_getting_started_path
    assert_redirected_to today_path
    get today_path
    assert_select "#getting_started", 0
    assert_select ".today-caught-up", 0, "still never caught up with no contacts and no deals"
  end

  test "members see the shorter getting-started panel without owner-only steps and dismiss is per member" do
    ApiToken.delete_all
    sign_in_as(users(:member))
    get today_path
    assert_select "#getting_started"
    assert_select "#getting_started [data-step='teammate']", 0
    assert_select "#getting_started [data-step='agent']"

    patch dismiss_getting_started_path
    get today_path
    assert_select "#getting_started", 0

    sign_in_as(users(:owner))
    get today_path
    assert_select "#getting_started"
  end
end
