require "test_helper"

class ScheduleRunsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    @schedule = TaskSchedule.create!(key: "check_ins", name: "Check-ins",
      steps: [ { "day" => 0, "title" => "Say thanks", "template" => "intro_email" }, { "day" => 5, "title" => "Call back" } ])
    @deal = deals(:renewal)
  end

  test "a deal page offers Start schedule only when a schedule can start, and none when there are none" do
    get deal_path(@deal)
    assert_select ".schedule-picker form[action=?]", deal_schedule_runs_path(@deal)
    assert_select ".schedule-picker button", text: /Check-ins/

    @schedule.archive!
    get deal_path(@deal)
    assert_select ".schedule-picker", 0
  end

  test "starting on a deal adds its tasks for the deal owner, shows the run with Stop, and template badges" do
    assert_difference -> { @deal.tasks.count }, 2 do
      post deal_schedule_runs_path(@deal), params: { task_schedule_id: @schedule.id }
    end
    assert_redirected_to deal_path(@deal)
    assert_equal "Started Check-ins: 2 tasks added.", flash[:notice]
    run = ScheduleRun.last
    assert_equal users(:member), run.started_by
    assert run.tasks.all? { |t| t.owner == @deal.owner }

    get deal_path(@deal)
    assert_select ".schedule-run", text: /Check-ins/
    assert_select ".schedule-run form[action=?]", stop_schedule_run_path(run)
    assert_select ".schedule-picker", 0, "a running schedule is not offered again"
    assert_select "a.task__template[href=?]", deal_message_template_path(@deal, message_templates(:intro_email))

    # The template link opens the template filled in for the deal.
    get deal_message_template_path(@deal, message_templates(:intro_email))
    assert_response :success
  end

  test "starting twice says so; stopping removes open tasks and keeps done ones" do
    post deal_schedule_runs_path(@deal), params: { task_schedule_id: @schedule.id }
    post deal_schedule_runs_path(@deal), params: { task_schedule_id: @schedule.id }
    assert_match "already running", flash[:alert]
    assert_equal 1, ScheduleRun.count

    run = ScheduleRun.last
    run.tasks.order(:due_on).first.complete!
    patch stop_schedule_run_path(run)
    assert_redirected_to deal_path(@deal)
    assert_equal "Stopped Check-ins; removed 1 open task.", flash[:notice]
    assert run.reload.stopped?
    assert_equal 1, run.tasks.count
  end

  test "a contact page starts schedules for the member starting them; a company page has none" do
    contact = contacts(:maya)
    get contact_path(contact)
    assert_select ".schedule-picker form[action=?]", contact_schedule_runs_path(contact)

    post contact_schedule_runs_path(contact), params: { task_schedule_id: @schedule.id }
    assert_redirected_to contact_path(contact)
    assert contact.tasks.where.not(schedule_run_id: nil).all? { |t| t.owner == users(:member) }

    get company_path(companies(:northstar))
    assert_select ".schedule-picker", 0
  end

  test "an unknown or archived schedule is refused" do
    @schedule.archive!
    assert_no_difference -> { ScheduleRun.count } do
      post deal_schedule_runs_path(@deal), params: { task_schedule_id: @schedule.id }
    end
    assert_equal "Choose a schedule.", flash[:alert]
  end
end
