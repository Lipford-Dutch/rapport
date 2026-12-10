require "application_system_test_case"

class TaskSchedulesTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "write a schedule, start it on a deal, open a step's template, then stop it" do
    within("nav[aria-label=Resources]") { click_link "Schedules" }
    assert_selector "h1", text: "Task schedules"
    first(:link, "Add a schedule").click
    assert_selector "h1", text: "New schedule"
    fill_in "Name", with: "Renewal cadence"
    select "Started by hand", from: "Starts"
    fill_in "step_day_0", with: "0"
    fill_in "step_title_0", with: "Send the introduction"
    select "Introduction email", from: "step_template_0"
    fill_in "step_day_1", with: "4"
    fill_in "step_title_1", with: "Call about the renewal"
    click_button "Save schedule"

    assert_text "Added the schedule Renewal cadence."
    within(find(".template-card", text: "Renewal cadence")) do
      assert_text "Day 0"
      assert_text "Day 4"
    end

    deal = deals(:renewal)
    visit deal_path(deal)
    find(".schedule-picker summary", text: "Start schedule").click
    click_button "Renewal cadence"
    assert_text "Started Renewal cadence: 2 tasks added."
    assert_selector ".schedule-run", text: "Renewal cadence"
    assert_selector ".task", text: "Send the introduction"
    assert_selector ".task", text: "Call about the renewal"
    assert_no_selector ".schedule-picker"

    find("a.task__template", text: "Introduction email").click
    assert_selector ".template-preview", text: "Introduction email"
    go_back

    accept_confirm do
      within(".schedule-run") { click_button "Stop" }
    end
    assert_text "Stopped Renewal cadence; removed 2 open tasks."
    assert_no_selector ".schedule-run"
    assert_no_selector ".task", text: "Call about the renewal"
  end

  test "marking a deal won starts its won schedule" do
    TaskSchedule.create!(name: "After a win", start_trigger: "on_won", steps: [ { "day" => 1, "title" => "Thank them" } ])
    deal = deals(:renewal)
    visit deal_path(deal)
    click_button "Mark as won"
    assert_text "Marked as won."
    assert_selector ".schedule-run", text: "After a win"
    assert_selector ".task", text: "Thank them"
  end
end
