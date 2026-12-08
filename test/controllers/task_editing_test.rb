require "test_helper"

class TaskEditingTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "editing a task changes its title, due date, owner and subject" do
    task = tasks(:send_quote)
    get edit_task_path(task)
    assert_response :success
    assert_select "select[name='task[subject]'] option[selected][value='Contact:202']"

    patch task_path(task), params: { task: { title: "Send the revised quote", due_on: "2026-03-02", owner_id: users(:owner).id, subject: "Deal:301" }, return_to: "/attention" }
    assert_redirected_to "/attention"
    task.reload
    assert_equal "Send the revised quote", task.title
    assert_equal Date.new(2026, 3, 2), task.due_on
    assert_equal users(:owner), task.owner
    assert_equal deals(:renewal), task.subject
  end

  test "a blank subject unlinks the task; an unknown one is refused" do
    task = tasks(:send_quote)
    patch task_path(task), params: { task: { subject: "" } }
    assert_redirected_to tasks_path
    assert_nil task.reload.subject

    patch task_path(task), params: { task: { subject: "User:1" } }
    assert_response :unprocessable_entity
    assert_nil task.reload.subject_type

    patch task_path(task), params: { task: { title: "" } }
    assert_response :unprocessable_entity
    assert_select ".form-errors, [role=alert]", text: /Title can't be blank/
  end

  test "one-click reschedule to tomorrow, next week or a chosen date" do
    task = tasks(:send_quote)
    travel_to Date.new(2026, 12, 9) do # a Wednesday
      patch reschedule_task_path(task, preset: "tomorrow"), as: :turbo_stream
      assert_response :success
      assert_select "turbo-stream[action=replace][target=task_402]"
      assert_equal Date.new(2026, 12, 10), task.reload.due_on

      patch reschedule_task_path(task, preset: "next_week")
      assert_equal Date.new(2026, 12, 14), task.reload.due_on

      patch reschedule_task_path(task), params: { due_on: "2027-01-05" }
      assert_equal Date.new(2027, 1, 5), task.reload.due_on

      patch reschedule_task_path(task), params: { due_on: "soon" }
      assert_equal Date.new(2027, 1, 5), task.reload.due_on
      assert_equal "Choose a new due date.", flash[:alert]
    end
  end

  test "task rows on the tasks page, Needs attention and a record show snooze buttons" do
    tasks(:send_quote).update!(due_on: Date.current)
    [ tasks_path, needs_attention_path, contact_path(contacts(:maya)) ].each do |path|
      get path
      assert_select "#task_402 form[action^='/tasks/402/reschedule']", 2, path
      assert_select "#task_402 a[href='#{edit_task_path(tasks(:send_quote))}']", 1, path
    end
  end

  test "the tasks page offers the private calendar link and rotating it" do
    get tasks_path
    assert_select ".calendar-feed code", text: "http://www.example.com/calendar/cal-member-token-0123456789abcdef.ics"

    patch calendar_token_path
    assert_redirected_to tasks_path
    assert_not_equal "cal-member-token-0123456789abcdef", users(:member).reload.calendar_token
    get calendar_feed_path(token: "cal-member-token-0123456789abcdef")
    assert_response :not_found
  end
end
