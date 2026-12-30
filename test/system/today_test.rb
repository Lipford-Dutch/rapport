require "application_system_test_case"

class TodayTest < ApplicationSystemTestCase
  setup do
    stages(:qualified).update!(rotting_days: 5)
    sign_in users(:owner)
  end

  test "Today shows the summary, a rotting deal that opens on click, and team activity" do
    find("body").send_keys("g", "a")
    assert_selector "h1", text: "Today"
    assert_selector "[data-metric='rotting']", text: "1"
    assert_selector ".today-activity .activity", minimum: 1

    within "#rotting-deals" do
      assert_selector ".chip--rot", text: /Rotting · \d+d/
      find("td[data-label='Days idle']").click
    end
    assert_selector "h1", text: "Northstar renewal"
    assert_selector ".page-heading .chip--rot", text: /Rotting · \d+d/
  end

  test "a task completed on Today stays in its place, crossed out, until the page is reloaded" do
    visit needs_attention_path
    task = tasks(:call_jordan)
    assert_selector "##{ActionView::RecordIdentifier.dom_id(task)}"
    find("##{ActionView::RecordIdentifier.dom_id(task)} .task__check").click
    assert_selector "##{ActionView::RecordIdentifier.dom_id(task)}.task--done"
    assert_selector ".today-status", text: "Task completed: #{task.title}"
    assert_selector "[data-metric='due-tasks']", text: /\A2\z/
    assert_selector "#taskless-deals", text: "Northstar renewal"
    assert_selector "#nav_count_attention", text: /\A3\z/
    assert task.reload.done?

    a_moment_later
    find("##{ActionView::RecordIdentifier.dom_id(task)} .task__check").click
    assert_selector "##{ActionView::RecordIdentifier.dom_id(task)}:not(.task--done)"
    assert_selector "#nav_count_attention", text: /\A4\z/
    assert_not task.reload.done?

    task.complete!
    visit today_path
    assert_no_selector "##{ActionView::RecordIdentifier.dom_id(task)}"
  end

  test "nothing on Today moves when a task is ticked, and all of a list can be ticked quickly" do
    original_size = page.current_window.size
    Task.create!(title: "Order the sign", due_on: Date.current + 2, owner: users(:owner))
    [ [ 1400, 900 ], [ 390, 844 ] ].each do |size|
      Task.update_all(completed_at: nil)
      page.current_window.resize_to(*size)
      visit today_path
      boxes = "[...document.querySelectorAll('.today-work .task__check')].map((box) => Math.round(box.getBoundingClientRect().y + scrollY))"
      before = page.evaluate_script(boxes)
      assert_operator before.size, :>=, 3
      all(".today-work .task__check").size.times do |n|
        page.execute_script("document.querySelectorAll('.today-work .task__check')[arguments[0]].click()", n)
        assert_selector ".today-work .task--done", count: n + 1
        assert_equal before, page.evaluate_script(boxes)
      end
      assert_equal 0, Task.where(owner: users(:owner)).open.where(due_on: ..Date.current + 7).count
    end
  ensure
    page.current_window.resize_to(*original_size) if original_size
  end

  test "getting-started panel appears on a fresh install and each step ticks from real data" do
    Task.delete_all
    Activity.delete_all
    Deal.delete_all
    Contact.delete_all
    ApiToken.delete_all
    users(:member).update!(deactivated_at: Time.current)

    visit today_path
    assert_selector "#getting_started"
    assert_selector "#getting_started .getting-started__progress", text: "0 of 4 done"
    assert_no_selector ".today-caught-up"

    contact = Contact.create!(first_name: "Alex", last_name: "Rivera", email: "alex@example.com")
    visit today_path
    assert_selector "#getting_started [data-step='contacts'].getting-started__step--done"
    assert_selector "#getting_started .getting-started__progress", text: "1 of 4 done"

    Deal.create!(name: "Starter deal", contact: contact, owner: users(:owner), stage: stages(:lead), pipeline: pipelines(:default))
    visit today_path
    assert_selector "#getting_started [data-step='deal'].getting-started__step--done"
    assert_selector "#getting_started .getting-started__progress", text: "2 of 4 done"

    users(:member).reactivate!
    visit today_path
    assert_selector "#getting_started [data-step='teammate'].getting-started__step--done"
    assert_selector "#getting_started .getting-started__progress", text: "3 of 4 done"

    ApiToken.generate_for!(user: users(:owner), name: "CLI", access_level: "read_write")
    visit today_path
    assert_no_selector "#getting_started"
  end

  test "Coming up shows next 7 days grouped by day in Mine and Team, and tiles collapse to a summary line on phones" do
    tomorrow = Date.current + 1
    in_three_days = Date.current + 3
    owner_task = Task.create!(title: "Owner tomorrow task", due_on: tomorrow, due_time: "09:30", owner: users(:owner), subject: contacts(:jordan))
    team_task = Task.create!(title: "Team upcoming task", due_on: in_three_days, owner: users(:member), subject: deals(:long_deal))

    visit today_path
    within "#coming_up" do
      assert_selector "[data-day='#{tomorrow.iso8601}']", text: owner_task.title
      assert_selector "[data-day='#{tomorrow.iso8601}'] .task__time", text: "9:30 AM"
      assert_no_text team_task.title
    end

    click_link "Team"
    within "#coming_up" do
      assert_selector "[data-day='#{tomorrow.iso8601}']", text: owner_task.title
      assert_selector "[data-day='#{in_three_days.iso8601}']", text: team_task.title
    end

    assert_selector ".today-metrics", visible: true
    assert_selector ".today-summary-line", visible: false

    original_size = page.current_window.size
    page.current_window.resize_to(390, 844)
    assert_selector ".today-summary-line", visible: true
    assert_selector ".today-metrics", visible: false
  ensure
    page.current_window.resize_to(*original_size) if original_size
  end
end
