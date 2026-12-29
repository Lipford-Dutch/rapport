require "test_helper"

class DomainEventTest < ActiveSupport::TestCase
  test "one instance retains each write's snapshot and actor through commit" do
    cursor = DomainEvent.maximum(:id)
    Contact.transaction do
      contact = Current.set(session: Session.new(user: users(:owner)), agent_name: "First") do
        Contact.create!(first_name: "Jo")
      end
      Current.set(session: Session.new(user: users(:member)), agent_name: "Second") do
        contact.update!(first_name: "Joanne")
      end
      contact.reload
      assert_empty DomainEvent.since(cursor)
    end

    events = DomainEvent.since(cursor).ordered
    assert_equal %w[contact.created contact.updated], events.pluck(:event_type)
    assert_equal %w[Jo Joanne], events.map { |event| event.payload["first_name"] }
    assert_equal [ users(:owner).id, users(:member).id ], events.pluck(:actor_id)
    assert_equal %w[First Second], events.pluck(:agent_name)
  end

  test "savepoint rollback discards only its writes and a suppressed write stays silent" do
    cursor = DomainEvent.maximum(:id)
    task = tasks(:call_jordan)
    Task.transaction do
      task.complete!
      Task.transaction(requires_new: true) do
        task.reopen!
        raise ActiveRecord::Rollback
      end
      Task.transaction(requires_new: true) { companies(:harbor).archive! }
      DomainEvent.suppress { task.reload.update!(title: "Suppressed") }
      task.reopen!
      assert_empty DomainEvent.since(cursor)
    end

    assert_equal %w[task.completed company.archived task.reopened], DomainEvent.since(cursor).ordered.pluck(:event_type)
  end

  test "activity creation, edit and deletion in one transaction each publish once" do
    cursor = DomainEvent.maximum(:id)
    Activity.transaction do
      entry = contacts(:maya).activities.create!(kind: "note", body: "First", user: users(:owner))
      entry.update!(body: "Second")
      entry.destroy!
    end

    events = DomainEvent.since(cursor).ordered
    assert_equal %w[activity.created activity.updated activity.deleted], events.pluck(:event_type)
    assert_equal [ "First", "Second", nil ], events.map { |event| event.payload["body"] }
  end

  test "emits after_commit events for contact lifecycle" do
    contact = Contact.create!(first_name: "Ada", last_name: "Lovelace", email: "ada-evt@example.com")
    created = DomainEvent.where(subject_type: "Contact", subject_id: contact.id, event_type: "contact.created").last
    assert created, "expected contact.created event"
    assert_equal "Ada", created.payload["first_name"]

    contact.update!(title: "Mathematician")
    updated = DomainEvent.where(subject_type: "Contact", subject_id: contact.id, event_type: "contact.updated").last
    assert updated, "expected contact.updated event"
    assert_includes updated.payload["changed_fields"], "title"

    contact.archive!
    assert DomainEvent.exists?(subject_type: "Contact", subject_id: contact.id, event_type: "contact.archived")

    contact.restore!
    assert DomainEvent.exists?(subject_type: "Contact", subject_id: contact.id, event_type: "contact.restored")
  end

  test "emits after_commit events for company lifecycle" do
    company = Company.create!(name: "Analytical Engine Co")
    assert DomainEvent.exists?(subject_type: "Company", subject_id: company.id, event_type: "company.created")

    company.update!(phone: "555-0100")
    assert DomainEvent.exists?(subject_type: "Company", subject_id: company.id, event_type: "company.updated")

    company.archive!
    assert DomainEvent.exists?(subject_type: "Company", subject_id: company.id, event_type: "company.archived")

    company.restore!
    assert DomainEvent.exists?(subject_type: "Company", subject_id: company.id, event_type: "company.restored")
  end

  test "emits after_commit events for deal lifecycle and stage transitions" do
    owner = users(:owner)
    contact = contacts(:maya)
    pipeline = pipelines(:default)
    first_stage = stages(:lead)
    second_stage = stages(:qualified)

    deal = Deal.create!(name: "Evented Deal", contact: contact, owner: owner, pipeline: pipeline, stage: first_stage, value: 5000)
    assert DomainEvent.exists?(subject_type: "Deal", subject_id: deal.id, event_type: "deal.created")

    deal.move_to!(second_stage, by: owner)
    moved = DomainEvent.where(subject_type: "Deal", subject_id: deal.id, event_type: "deal.stage_changed").last
    assert moved, "expected deal.stage_changed event"
    assert_equal first_stage.key, moved.payload["from_stage_key"]
    assert_equal second_stage.key, moved.payload["to_stage_key"]

    deal.win!(by: owner, start_schedules: false)
    assert DomainEvent.exists?(subject_type: "Deal", subject_id: deal.id, event_type: "deal.won")

    deal.reopen!(by: owner)
    assert DomainEvent.exists?(subject_type: "Deal", subject_id: deal.id, event_type: "deal.reopened")

    deal.lose!(reason: "Timing", by: owner, start_schedules: false)
    lost = DomainEvent.where(subject_type: "Deal", subject_id: deal.id, event_type: "deal.lost").last
    assert lost
    assert_equal "Timing", lost.payload["lost_reason"]

    deal.archive!
    assert DomainEvent.exists?(subject_type: "Deal", subject_id: deal.id, event_type: "deal.archived")

    deal.restore!
    assert DomainEvent.exists?(subject_type: "Deal", subject_id: deal.id, event_type: "deal.restored")
  end

  test "emits after_commit events for tasks and non-system activities" do
    owner = users(:owner)
    contact = contacts(:maya)

    task = Task.create!(title: "Follow up", due_on: Date.current, owner: owner, subject: contact)
    assert DomainEvent.exists?(subject_type: "Task", subject_id: task.id, event_type: "task.created")

    task.complete!
    assert DomainEvent.exists?(subject_type: "Task", subject_id: task.id, event_type: "task.completed")

    task.reopen!
    assert DomainEvent.exists?(subject_type: "Task", subject_id: task.id, event_type: "task.reopened")

    activity = contact.activities.create!(kind: "call", body: "Spoke briefly", user: owner)
    assert DomainEvent.exists?(subject_type: "Activity", subject_id: activity.id, event_type: "activity.created")

    activity.update!(body: "Spoke for 15 minutes")
    assert DomainEvent.exists?(subject_type: "Activity", subject_id: activity.id, event_type: "activity.updated")

    activity_id = activity.id
    activity.destroy!
    assert DomainEvent.exists?(subject_type: "Activity", subject_id: activity_id, event_type: "activity.deleted")

    sys_activity = contact.activities.create!(kind: "note", body: "System entry", user: owner, system_entry: true)
    assert_not DomainEvent.exists?(subject_type: "Activity", subject_id: sys_activity.id)
  end

  test "matching_types supports exact types and wildcards, dedup_key deduplicates, and prune! deletes old events" do
    e1 = DomainEvent.emit!(event_type: "deal.won", subject_type: "Deal", subject_id: 1, dedup_key: "unique:1")
    e2 = DomainEvent.emit!(event_type: "deal.won", subject_type: "Deal", subject_id: 1, dedup_key: "unique:1")
    assert_not_nil e1
    assert_nil e2

    e3 = DomainEvent.emit!(event_type: "task.due", subject_type: "Task", subject_id: 2, occurred_at: 45.days.ago)

    assert_includes DomainEvent.matching_types("deal.*").pluck(:id), e1.id
    assert_not_includes DomainEvent.matching_types("deal.*").pluck(:id), e3.id
    assert_includes DomainEvent.matching_types("deal.won,task.due").pluck(:id), e3.id

    pruned = DomainEvent.prune!(retention_days: 30)
    assert_operator pruned, :>=, 1
    assert_not DomainEvent.exists?(e3.id)
    assert DomainEvent.exists?(e1.id)
  end
end
