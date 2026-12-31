require "test_helper"

class TasksControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
  end

  test "index lists open tasks with due chips, and done tasks on the Done tab" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get tasks_path(owner: "team")
      assert_response :success
      assert_select "#task_401 .chip--overdue", "Overdue · 9d"
      assert_select "#task_402 .chip--attention", "Today"
      assert_select "#task_404 .chip", 0
      assert_select "#task_403", 0
      assert_select "#task_401 a.task__about", "Northstar renewal"
    end

    get tasks_path(view: "done", owner: "team")
    assert_select "#task_403.task--done"
    assert_select "#task_401", 0
  end

  test "new and create from the list" do
    get new_task_path
    assert_response :success

    assert_difference -> { Task.count }, 1 do
      post tasks_path, params: { task: { title: "Order samples", due_on: "2026-03-05", owner_id: 2 } }
    end
    assert_redirected_to tasks_path
    task = Task.order(:id).last
    assert_nil task.subject
    assert_equal users(:member), task.owner

    post tasks_path, params: { task: { title: "", due_on: "" } }
    assert_response :unprocessable_entity
  end

  test "create from a contact, company or deal page" do
    { contact_tasks_path(contacts(:jordan)) => contacts(:jordan),
      company_tasks_path(companies(:harbor)) => companies(:harbor),
      deal_tasks_path(deals(:long_deal)) => deals(:long_deal) }.each do |path, subject|
      assert_difference -> { subject.tasks.count }, 1 do
        post path, params: { task: { title: "Follow up", due_on: "2026-03-01" } }
      end
      assert_redirected_to subject
      assert_equal users(:owner), Task.order(:id).last.owner
    end

    post deal_tasks_path(deals(:renewal)), params: { task: { title: "", due_on: "2026-03-01" } }
    assert_redirected_to deal_path(deals(:renewal))
    assert_match "Title can't be blank", flash[:alert]
  end

  test "complete and reopen answer with a Turbo Stream replacing the row" do
    task = tasks(:call_jordan)
    patch complete_task_path(task), as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action='replace'][target='task_401'] template li.task--done"
    assert task.reload.done?

    patch reopen_task_path(task), as: :turbo_stream
    assert_select "turbo-stream[target='task_401'] template li.task:not(.task--done)"
    assert_not task.reload.done?

    patch complete_task_path(task)
    assert_redirected_to tasks_path
  end

  test "record pages show linked deals and open tasks" do
    get contact_path(contacts(:jordan))
    assert_select "a.table__name", text: "Northstar renewal"
    assert_select "a.table__name", text: "Northstar pilot"

    get contact_path(contacts(:maya))
    assert_select "#task_402"

    get company_path(companies(:harbor))
    assert_select "a.table__name", text: /Maya Patel/
    assert_select "a.table__name", text: "Harbor spring order"
    assert_select "#task_404"

    get deal_path(deals(:renewal))
    assert_select "#task_401"
    get deal_path(deals(:spring_order))
    assert_select "#task_403", 0, "a done task is not an open task"
  end

  test "the list opens on one's own tasks, and every link on it keeps the choice" do
    get tasks_path
    assert_select "#task_401"
    assert_select "#task_402", 0
    get tasks_path(owner: "team")
    assert_select "#task_402"
    assert_select "a[href=?]", tasks_path(view: "done", owner: "team"), text: "Done"
    assert_select "a[href=?]", tasks_path(view: "open", owner: "team", format: "csv")
  end

  test "ticking a task on Today redraws its sections, tiles and the sidebar's counts" do
    travel_to Time.utc(2026, 2, 10, 12) do
      sign_in_as(users(:owner))
      patch complete_task_path(tasks(:call_jordan), from: "today", owner: "mine"), as: :turbo_stream
      assert_select "turbo-stream[action='replace'][target='today_work'] template" do
        assert_select "[data-metric='due-tasks']", "0"
        assert_select "#task_401", 0
        assert_select "#taskless-deals a.table__name", "Northstar renewal"
        assert_select ".today-status", /Task completed: Call Jordan/
      end
      assert_select "turbo-stream[target='nav_count_attention'] template span", "0"
      assert_select "turbo-stream[target='nav_count_tasks'] template span", "2"

      patch reschedule_task_path(tasks(:send_quote), preset: "tomorrow", from: "today", owner: "team"), as: :turbo_stream
      assert_select "turbo-stream[target='today_work'] [data-metric='due-tasks']", "0"
    end
  end

  test "a task finished since Today was opened keeps its place there, and no other finished one" do
    travel_to Time.utc(2026, 2, 10, 12) do
      sign_in_as(users(:owner))
      tasks(:send_quote).update!(completed_at: 1.hour.ago)
      get today_path(owner: "team")
      assert_select "#task_402", 0
      since = css_select("#task_401 input[name='since']").first["value"]

      patch complete_task_path(tasks(:call_jordan), from: "today", owner: "team", since: since), as: :turbo_stream
      assert_select "turbo-stream[target='today_work'] template" do
        assert_select "#task_401.task--done .task__check[aria-checked='true']"
        assert_select "#task_402", 0
        assert_select "[data-metric='due-tasks']", "0"
        assert_select ".today-caught-up", 0
      end
      travel 1.minute
      get today_path(owner: "team")
      assert_select "#task_401", 0
    end
  end

  test "a wrong or old time in the form shows no finished task" do
    tasks(:call_jordan).update!(completed_at: 2.days.ago)
    [ "yesterday", 1.year.ago.iso8601, "" ].each do |since|
      patch complete_task_path(tasks(:send_quote), from: "today", owner: "team", since: since), as: :turbo_stream
      assert_response :success
      assert_select "#task_401", 0
    end
  end

  test "a task ticked on its own record's page does not grow a link to that page" do
    get deal_path(deals(:renewal))
    assert_select "#task_401 input[name='from'][value='record']"
    patch complete_task_path(tasks(:call_jordan), from: "record"), as: :turbo_stream
    assert_select "turbo-stream[target='task_401'] a.task__about", 0
  end

  test "adding a task on a record redraws its task list in place; a bad one keeps what was typed" do
    deal = deals(:long_deal)
    post deal_tasks_path(deal), params: { task: { title: "Send samples", due_on: "2026-03-01", owner_id: 2 } }, as: :turbo_stream
    assert_select "turbo-stream[action='replace'][target='tasks_deal_305'] template" do
      assert_select ".task__title", "Send samples"
      assert_select "[role=status]", /Task added for Sam Chen/
    end

    post deal_tasks_path(deal), params: { task: { title: "No date", due_on: "" } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "[role=alert]", /Due on can't be blank/
    assert_select "input[name='task[title]'][value='No date']"
  end

  test "open tasks are grouped into Overdue, Today, This week and Later, and heading Add button is gone" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get tasks_path(owner: "team")
      assert_response :success
      assert_select ".page-heading a[href='#{new_task_path}']", 0
      assert_select "#tasks-group-overdue", "Overdue"
      assert_select "#tasks-group-today", "Today"
      assert_select "#tasks-group-this-week", "This week"
      assert_select "#tasks-group-later", "Later"
    end
  end

  test "create from Tasks page supports due_time, notes, and About subject; CSV export includes both" do
    assert_difference -> { Task.count }, 1 do
      post tasks_path, params: {
        task: {
          title: "Confirm delivery",
          due_on: "2026-03-05",
          due_time: "14:30",
          notes: "Call loading dock first",
          subject: "Contact:201",
          owner_id: users(:owner).id
        }
      }
    end
    assert_redirected_to tasks_path
    task = Task.order(:id).last
    assert_equal "14:30", task.due_time
    assert_equal "Call loading dock first", task.notes
    assert_equal contacts(:jordan), task.subject

    get tasks_path(view: "open", owner: "team", format: "csv")
    assert_response :success
    rows = CSV.parse(response.body, headers: true)
    assert_includes rows.headers, "due_time"
    assert_includes rows.headers, "notes"
    exported = rows.find { |r| r["id"] == task.id.to_s }
    assert_equal "14:30", exported["due_time"]
    assert_equal "Call loading dock first", exported["notes"]
  end
end
