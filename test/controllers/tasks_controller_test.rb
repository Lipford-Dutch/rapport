require "test_helper"

class TasksControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:owner))
  end

  test "index lists open tasks with due chips, and done tasks on the Done tab" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get tasks_path
      assert_response :success
      assert_select "#task_401 .chip--overdue", "Overdue · 9d"
      assert_select "#task_402 .chip--attention", "Today"
      assert_select "#task_404 .chip", 0
      assert_select "#task_403", 0
      assert_select "#task_401 a.task__about", "Northstar renewal"
    end

    get tasks_path(view: "done")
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
end
