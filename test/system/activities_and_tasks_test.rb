require "application_system_test_case"

class ActivitiesAndTasksTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "log an activity on a contact without a page reload" do
    click_link "Jordan Ellis"
    page.execute_script("window.pageMarker = 'kept'")
    find("label", text: "Meeting").click
    fill_in "What happened", with: "Walked through the renewal terms."
    click_button "Log activity"

    within "#timeline_contact_201" do
      assert_selector ".activity:first-child", text: "Walked through the renewal terms."
      assert_selector ".activity:first-child .activity__label", text: "Meeting"
    end
    assert_field "What happened", with: ""
    assert_equal "kept", page.evaluate_script("window.pageMarker")
  end

  test "add a task from a deal, complete it from the task list and reopen it" do
    visit deal_path(deals(:long_deal))
    fill_in "Task", with: "Send the revised catalog"
    click_button "Add a task"
    assert_selector ".task", text: "Send the revised catalog"

    click_link "Tasks"
    page.execute_script("window.pageMarker = 'kept'")
    task = Task.find_by!(title: "Send the revised catalog")
    find("##{ActionView::RecordIdentifier.dom_id(task)} .task__check").click
    assert_selector "##{ActionView::RecordIdentifier.dom_id(task)}.task--done"
    assert task.reload.done?

    find("##{ActionView::RecordIdentifier.dom_id(task)} .task__check").click
    assert_no_selector "##{ActionView::RecordIdentifier.dom_id(task)}.task--done"
    assert_not task.reload.done?
    assert_equal "kept", page.evaluate_script("window.pageMarker")
  end

  test "adding a task on a record keeps the page where it was" do
    visit deal_path(deals(:long_deal))
    page.execute_script("window.pageMarker = 'kept'")
    fill_in "Task", with: "Call about samples"
    scroll_to find_button("Add a task"), align: :top
    before = page.evaluate_script("window.scrollY")
    assert_operator before, :>, 0
    click_button "Add a task"
    assert_selector ".task", text: "Call about samples"
    assert_operator (page.evaluate_script("window.scrollY") - before).abs, :<, 80
    assert_equal "kept", page.evaluate_script("window.pageMarker")
    assert_field "Task", with: ""
  end

  test "a call logged for an earlier time goes to its place, in the browser's own time" do
    visit contact_path(contacts(:jordan))
    find("label", text: "Call", match: :first).click
    fill_in "What happened", with: "Left a message."
    local = page.evaluate_script("new Date(2026, 0, 10, 15, 30).toISOString()")
    page.execute_script("document.querySelector('.composer .when-field__input').value = '2026-01-10T15:30'")
    click_button "Log activity"
    assert_selector "#timeline_contact_201 .activity:last-child", text: "Left a message."
    assert_selector "#timeline_contact_201 .activity:last-child time", text: "Jan 10, 2026 · 3:30 PM"
    assert_equal Time.iso8601(local), Activity.find_by!(body: "Left a message.").occurred_at
  end

  test "Today lists overdue work and is reachable with g a" do
    find("body").send_keys("g", "a")
    assert_selector "h1", text: "Today"
    assert_selector "#task_401 .chip--overdue"
    assert_no_link "Harbor catalog project"
    click_link "Team"
    assert_link "Harbor catalog project"

    find("body").send_keys("g", "t")
    assert_selector "h1", text: "Tasks"
    find("body").send_keys("g", "d")
    assert_selector "h1", text: "Deals"
  end

  test "agent-logged activity shows Agent · Member on the timeline" do
    Rapport::Records.log_activity(
      subject_type: "contact",
      subject_id: contacts(:jordan).id,
      kind: "note",
      body: "Prepared renewal summary before the call.",
      actor: users(:member),
      agent_name: "Codex"
    )

    visit contact_path(contacts(:jordan))
    within "#timeline_contact_#{contacts(:jordan).id}" do
      assert_selector ".activity:first-child", text: "Prepared renewal summary before the call."
      assert_selector ".activity:first-child .agent-meta", text: "Codex · Sam Chen"
    end
  end

  test "edit an entry in place, pin it, and snooze a task by one click" do
    visit contact_path(contacts(:jordan))
    within "#activity_501" do
      find(".activity__menu-button", visible: :all).click
      click_link "Edit"
      fill_in "What happened", with: "Intro call; asked for annual pricing."
      click_button "Save"
    end
    assert_selector "#activity_501 .activity__body", text: "asked for annual pricing"

    within "#activity_501" do
      find(".activity__menu-button", visible: :all).click
      click_button "Pin to top"
    end
    assert_selector ".pinned #pinned_activity_501", text: "asked for annual pricing"

    visit tasks_path(owner: "team")
    task = tasks(:send_quote)
    find("#task_#{task.id}").hover
    within("#task_#{task.id}") { click_button "Tomorrow" }
    assert_selector "#task_#{task.id} time[datetime='#{(Date.current + 1).iso8601}']"
    assert_equal Date.current + 1, task.reload.due_on
  end
end
