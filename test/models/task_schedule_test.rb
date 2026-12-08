require "test_helper"

class TaskScheduleTest < ActiveSupport::TestCase
  def schedule(attrs = {})
    TaskSchedule.create!({
      name: "Check-ins",
      start_trigger: "manual",
      steps: [
        { "day" => 0, "title" => "Say thanks", "template" => "intro_email" },
        { "day" => 3, "title" => "Call back" },
        { "day" => 10, "title" => "Send the follow-up", "template" => "follow_up" }
      ]
    }.merge(attrs))
  end

  test "a schedule made in the app gets a key from its name; steps from a form become integers" do
    s = TaskSchedule.create!(name: "After the visit", steps: [
      { "day" => " 2 ", "title" => " Call ", "template" => "" },
      { "day" => "", "title" => "" }
    ])
    assert_equal "after_the_visit", s.key
    assert_equal [ { "day" => 2, "title" => "Call" } ], s.steps
    assert_equal "manual", s.start_trigger
    assert_equal "after_the_visit_2", TaskSchedule.create!(name: "After the visit", steps: [ { "day" => 1, "title" => "x" } ]).key
  end

  test "validates trigger and steps" do
    s = TaskSchedule.new(name: "x", start_trigger: "on_moved", steps: [])
    refute s.valid?
    assert_includes s.errors[:start_trigger], "is not included in the list"
    assert_includes s.errors[:base], "Add at least one step"

    s = TaskSchedule.new(name: "x", steps: [
      { "day" => -1, "title" => "a" }, { "day" => "soon", "title" => "b" }, { "day" => 1, "title" => " " },
      { "day" => 1, "title" => "c", "template" => "Not A Key!" }, { "day" => 1, "title" => "d", "when" => "x" }
    ])
    refute s.valid?
    assert_includes s.errors[:base], "Step 1 day must be a whole number from 0 to #{TaskSchedule::MAX_DAY}"
    assert_includes s.errors[:base], "Step 2 day must be a whole number from 0 to #{TaskSchedule::MAX_DAY}"
    assert_includes s.errors[:base], "Step 3 needs a title"
    assert_includes s.errors[:base], "Step 4 template must be a template key"
    assert_includes s.errors[:base], "Step 5 has unknown keys: when"
  end

  test "starting makes a run and one ordinary open task per step, due from the start date" do
    s = schedule
    deal = deals(:renewal)
    run = s.start_for!(deal, owner: users(:member), by: users(:owner), start_date: Date.new(2026, 3, 1))

    tasks = run.tasks.order(:due_on)
    assert_equal [ Date.new(2026, 3, 1), Date.new(2026, 3, 4), Date.new(2026, 3, 11) ], tasks.map(&:due_on)
    assert_equal [ "intro_email", nil, "follow_up" ], tasks.map(&:template_key)
    assert tasks.all? { |t| t.subject == deal && t.owner == users(:member) && !t.done? }
    assert_includes deal.open_tasks, tasks.first
    assert_equal users(:owner), run.started_by
    assert run.running?
    assert_equal [ run ], deal.running_schedule_runs.to_a
    assert_equal message_templates(:intro_email), tasks.first.message_template
    assert_match "Started the Check-ins schedule (3 tasks)", deal.activities.first.body
    assert deal.activities.first.system_entry?
  end

  test "will not start twice on the same record while running, nor when archived, nor on a company" do
    s = schedule
    s.start_for!(contacts(:jordan), owner: users(:owner))
    error = assert_raises(ActiveRecord::RecordInvalid) { s.start_for!(contacts(:jordan), owner: users(:owner)) }
    assert_match "already running", error.message
    assert_equal 1, ScheduleRun.count

    assert_raises(ActiveRecord::RecordInvalid) { s.start_for!(companies(:northstar), owner: users(:owner)) }

    s.archive!
    assert_raises(ActiveRecord::RecordInvalid) { s.start_for!(contacts(:maya), owner: users(:owner)) }
  end

  test "a run whose tasks are all done no longer counts as running and can start again" do
    s = schedule
    run = s.start_for!(contacts(:jordan), owner: users(:owner))
    run.tasks.each(&:complete!)
    refute run.running?
    refute s.running_on?(contacts(:jordan))
    assert s.start_for!(contacts(:jordan), owner: users(:owner))
  end

  test "stopping removes the run's open tasks, keeps the completed ones and logs it" do
    s = schedule
    deal = deals(:renewal)
    run = s.start_for!(deal, owner: users(:owner))
    done = run.tasks.order(:due_on).first
    done.complete!
    other = Task.create!(title: "Unrelated", due_on: Date.current, owner: users(:owner), subject: deal)

    assert_equal 2, run.stop!(by: users(:owner))
    assert run.stopped?
    refute run.running?
    assert_equal [ done ], run.tasks.reload.to_a
    assert Task.exists?(other.id)
    assert_match "Stopped the Check-ins schedule (removed 2 open tasks)", deal.activities.first.body
    assert_equal 0, run.stop!, "stopping twice changes nothing"
  end

  test "winning a deal starts on_won schedules once; losing starts on_lost ones; manual and archived never" do
    won = schedule(name: "Won", start_trigger: "on_won")
    lost = schedule(name: "Lost", start_trigger: "on_lost")
    schedule(name: "Manual")
    schedule(name: "Old", start_trigger: "on_won").archive!

    deal = deals(:renewal)
    travel_to Date.new(2026, 5, 1) do
      deal.win!(by: users(:member))
    end
    assert_equal [ won ], deal.schedule_runs.map(&:task_schedule)
    run = deal.schedule_runs.first
    assert_equal users(:member), run.started_by
    assert_equal deal.owner, run.tasks.first.owner
    assert_equal Date.new(2026, 5, 1), run.started_on

    # Reopened and won again while the first run is still going: no second run.
    deal.reopen!(by: users(:member))
    deal.win!(by: users(:member))
    assert_equal 1, deal.schedule_runs.count

    other = Deal.create!(name: "Another", contact: contacts(:maya), owner: users(:owner), stage: deals(:renewal).stage)
    other.lose!(reason: "Went elsewhere", by: users(:owner))
    assert_equal [ lost ], other.schedule_runs.map(&:task_schedule)
  end

  test "an outcome applied without schedules (an import of a closed deal) starts nothing" do
    schedule(start_trigger: "on_won")
    deals(:renewal).win!(by: users(:owner), start_schedules: false)
    assert_equal 0, ScheduleRun.count
  end

  test "scheduled tasks show their run and template in the CLI hash" do
    run = schedule.start_for!(deals(:renewal), owner: users(:owner))
    hash = run.tasks.order(:due_on).first.to_cli_hash
    assert_equal run.id, hash[:schedule_run_id]
    assert_equal "intro_email", hash[:template_key]
  end
end
