require "application_system_test_case"

class TodayTest < ApplicationSystemTestCase
  setup do
    stages(:qualified).update!(rotting_days: 5)
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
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

  test "a task completed on Today leaves the queue" do
    visit needs_attention_path
    task = tasks(:call_jordan)
    assert_selector "##{ActionView::RecordIdentifier.dom_id(task)}"
    find("##{ActionView::RecordIdentifier.dom_id(task)} .task__check").click
    assert_no_selector "##{ActionView::RecordIdentifier.dom_id(task)}"
    assert_selector ".today-status", text: "Task completed: #{task.title}"
    assert_selector "[data-metric='due-tasks']", text: /\A2\z/
    assert_selector "#taskless-deals", text: "Northstar renewal"
    assert_selector "#nav_count_attention", text: /\A3\z/
    assert task.reload.done?

    click_button "Undo"
    assert_selector "##{ActionView::RecordIdentifier.dom_id(task)}"
    assert_selector "#nav_count_attention", text: /\A4\z/
    assert_not task.reload.done?
  end
end
