require "application_system_test_case"

class ActivitiesAndTasksTest < ApplicationSystemTestCase
  setup do
    sign_in users(:owner)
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

    expecting_new_page { click_link "Tasks" } # The deal's page has the same check box.
    page.execute_script("window.pageMarker = 'kept'")
    task = Task.find_by!(title: "Send the revised catalog")
    find("##{ActionView::RecordIdentifier.dom_id(task)} .task__check").click
    assert page.has_css?("##{ActionView::RecordIdentifier.dom_id(task)}.task--done"),
      "the task does not show as done; the page is #{page.current_path}, done in the database: #{task.reload.done?}"
    assert task.reload.done?

    a_moment_later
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

  test "Tasks page groups open tasks, adds a task with searchable About picker, and shows time and notes" do
    today = Date.current
    Task.create!(title: "Overdue item", due_on: today - 2, owner: users(:owner))
    Task.create!(title: "Today item", due_on: today, due_time: "10:00", owner: users(:owner))
    Task.create!(title: "This week item", due_on: today + 3, owner: users(:owner))
    Task.create!(title: "Later item", due_on: today + 14, owner: users(:owner))

    visit tasks_path
    assert_no_selector ".page-heading a", text: "Add a task"
    assert_selector "#tasks-group-overdue", text: "Overdue"
    assert_selector "#tasks-group-today", text: "Today"
    assert_selector "#tasks-group-this-week", text: "This week"
    assert_selector "#tasks-group-later", text: "Later"

    fill_in "Task", with: "Review renewal contract"
    fill_in "About", with: "Jordan"
    find(".combobox__option", text: "Jordan Ellis").click
    page.execute_script("document.querySelector('.task-form input[type=\"time\"]').value = '14:30'")
    click_button "Add a task"

    assert_selector ".task", text: "Review renewal contract"
    created = Task.find_by!(title: "Review renewal contract")
    assert_equal contacts(:jordan), created.subject
    assert_equal "14:30", created.due_time
    assert_selector "#task_#{created.id} .task__about", text: "Jordan Ellis"
    assert_selector "#task_#{created.id} .task__time", text: "2:30 PM"

    find("#task_#{created.id}").hover
    find("#task_#{created.id} .task__edit").click
    fill_in "Notes", with: "Confirm annual pricing tier before calling."
    click_button "Save"

    assert_selector "#task_#{created.id} .task__note-trigger"
    find("#task_#{created.id} .task__note-trigger").click
    assert_selector "#task_#{created.id} .task__note-body", text: "Confirm annual pricing tier before calling."
  end

  test "activity composer Remind me creates a follow-up task in the same submit" do
    visit contact_path(contacts(:jordan))
    remind_date = (Date.current + 4).iso8601
    fill_in "What happened", with: "Sent updated quote for review."
    page.execute_script("document.querySelector('.composer__remind-input').value = '#{remind_date}'")
    click_button "Log activity"

    within "#timeline_contact_#{contacts(:jordan).id}" do
      assert_selector ".activity:first-child", text: "Sent updated quote for review."
    end
    within "#tasks_contact_#{contacts(:jordan).id}" do
      assert_selector ".task", text: "Follow up: Sent updated quote for review."
    end
  end

  test "phone task touch targets are at least 44x44 px and pages do not scroll sideways at 390 px (B19)" do
    deal = Deal.create!(
      name: "Tabitha Wickersham 2020 Halden Kestrel Touring AWD",
      contact: contacts(:jordan),
      owner: users(:owner),
      stage: stages(:lead),
      pipeline: pipelines(:default)
    )
    task = Task.create!(
      title: "Confirm today's showroom appointment with Tabitha!",
      due_on: Date.current,
      due_time: "14:30",
      notes: "Long follow-up note with details about pricing, delivery schedule, and a_very_long_unbroken_reference_token_1234567890.",
      owner: users(:owner),
      subject: deal
    )
    { 390 => [ today_path, tasks_path, deal_path(deal) ], 320 => [ today_path, tasks_path ] }.each do |width, paths|
      page.driver.browser.execute_cdp(
        "Emulation.setDeviceMetricsOverride",
        width: width, height: 844, deviceScaleFactor: 1, mobile: true
      )

      overflow_probe = <<~JS
        (() => {
          const limit = #{width};
          const offenders = [];
          for (const el of document.querySelectorAll('body *')) {
            const style = getComputedStyle(el);
            if (style.display === 'none' || style.visibility === 'hidden') continue;
            if (el.closest('[hidden], .sr-only, .sidebar')) continue;
            const r = el.getBoundingClientRect();
            if (r.width === 0 || r.height === 0) continue;
            if (r.right > limit + 0.5) {
              offenders.push(`${el.tagName.toLowerCase()}.${[...el.classList].join('.')}: right=${Math.round(r.right)}`);
            }
          }
          return { scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth, offenders: offenders.slice(0, 10) };
        })()
      JS

      paths.each do |path|
        visit path
        assert_selector "#task_#{task.id}"

        closed = page.evaluate_script(overflow_probe)
        assert_equal width, closed["scrollWidth"], "Overflow at #{width}px on #{path} (notes closed): #{closed.inspect}"
        assert_empty closed["offenders"], "Elements past #{width}px on #{path} (notes closed): #{closed['offenders'].inspect}"

        find("#task_#{task.id} .task__note-trigger").click
        assert_selector "#task_#{task.id} .task__note-body", text: "Long follow-up note"
        opened = page.evaluate_script(overflow_probe)
        assert_equal width, opened["scrollWidth"], "Overflow at #{width}px on #{path} (notes open): #{opened.inspect}"
        assert_empty opened["offenders"], "Elements past #{width}px on #{path} (notes open): #{opened['offenders'].inspect}"
      end
    end

    page.driver.browser.execute_cdp(
      "Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    )
    visit tasks_path
    assert_selector "#task_#{task.id}"

    rects = page.evaluate_script(<<~JS)
      (() => {
        const row = document.querySelector('#task_#{task.id}');
        const selectors = [
          ['check', '.task__check'],
          ['tomorrow', 'button[aria-label*="tomorrow"]'],
          ['next_week', 'button[aria-label*="next week"]'],
          ['edit', '.task__edit']
        ];
        return Object.fromEntries(selectors.map(([name, sel]) => {
          const r = row.querySelector(sel).getBoundingClientRect();
          return [name, { width: Math.round(r.width), height: Math.round(r.height) }];
        }));
      })()
    JS

    rects.each do |name, box|
      assert_operator box["width"], :>=, 44, "#{name} width was #{box['width']}px (expected >= 44)"
      assert_operator box["height"], :>=, 44, "#{name} height was #{box['height']}px (expected >= 44)"
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
