require "test_helper"

class TaskSchedulesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    @schedule = TaskSchedule.create!(key: "check_ins", name: "Check-ins", start_trigger: "manual", pack_name: "general",
      steps: [ { "day" => 1, "title" => "Say thanks", "template" => "intro_email" }, { "day" => 5, "title" => "Call" } ])
  end

  test "lists active schedules with their steps, template links and actions" do
    get schedules_path
    assert_response :success
    assert_select "h2", text: "Check-ins"
    assert_match "From general pack", response.body
    assert_select ".schedule-steps li", 2
    assert_select ".schedule-steps a[href=?]", edit_template_path(message_templates(:intro_email))
    assert_select "a[href=?]", edit_schedule_path(@schedule)
    assert_select "form[action=?]", archive_schedule_path(@schedule)
    assert_select "nav[aria-label=Resources] a[href=?][aria-current=page]", schedules_path
  end

  test "creates a schedule from the step rows, skipping blank rows" do
    get new_schedule_path
    assert_response :success
    assert_select "input[name=?]", "task_schedule[steps][][day]", TaskSchedulesController::BLANK_STEP_ROWS
    assert_select "select[name=?] option[value=intro_email]", "task_schedule[steps][][template]"

    assert_difference -> { TaskSchedule.count }, 1 do
      post schedules_path, params: { task_schedule: { name: "After a win", start_trigger: "on_won", steps: [
        { day: "1", title: "Thank them", template: "follow_up" },
        { day: "30", title: "Ask for a review", template: "" },
        { day: "", title: "", template: "" }
      ] } }
    end
    assert_redirected_to schedules_path
    created = TaskSchedule.order(:id).last
    assert_equal "on_won", created.start_trigger
    assert_equal [ { "day" => 1, "title" => "Thank them", "template" => "follow_up" }, { "day" => 30, "title" => "Ask for a review" } ], created.steps
    assert_nil created.pack_name
  end

  test "shows errors for an invalid schedule" do
    assert_no_difference -> { TaskSchedule.count } do
      post schedules_path, params: { task_schedule: { name: "", start_trigger: "manual", steps: [ { day: "", title: "", template: "" } ] } }
    end
    assert_response :unprocessable_entity
    assert_match "Add at least one step", response.body
  end

  test "edits steps, archives and restores" do
    get edit_schedule_path(@schedule)
    assert_response :success
    assert_select "input[name=?][value=?]", "task_schedule[steps][][title]", "Say thanks"

    patch schedule_path(@schedule), params: { task_schedule: { name: "Check-ins", start_trigger: "manual", steps: [ { day: "2", title: "Only step", template: "" } ] } }
    assert_redirected_to schedules_path
    assert_equal [ { "day" => 2, "title" => "Only step" } ], @schedule.reload.steps

    patch archive_schedule_path(@schedule)
    assert @schedule.reload.archived?
    get schedules_path(archived: "1")
    assert_select "form[action=?]", restore_schedule_path(@schedule)

    patch restore_schedule_path(@schedule)
    refute @schedule.reload.archived?
  end
end
