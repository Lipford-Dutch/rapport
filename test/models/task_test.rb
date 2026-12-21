require "test_helper"

class TaskTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 2, 10)

  test "requires a title, a due date and an owner" do
    task = Task.new
    assert_not task.valid?
    %i[title due_on owner].each { |attr| assert task.errors.key?(attr), "expected an error on #{attr}" }
  end

  test "subject is optional and limited to contacts, companies and deals" do
    assert tasks(:price_list).valid?
    task = tasks(:price_list)
    task.subject_type = "User"
    assert_not task.valid?
  end

  test "subject must exist when subject_type or subject_id is given" do
    [
      { subject_type: "Deal", subject_id: -5 },
      { subject_type: "Contact", subject_id: 99_999 },
      { subject_type: "Company", subject_id: nil },
      { subject_type: nil, subject_id: contacts(:jordan).id }
    ].each do |attrs|
      task = Task.new(title: "Follow up", due_on: TODAY, owner: users(:owner), **attrs)
      assert_not task.valid?, attrs.inspect
      assert_includes task.errors.full_messages, "Subject must exist"
    end

    no_subject = Task.new(title: "Standalone", due_on: TODAY, owner: users(:owner))
    assert no_subject.valid?

    existing = tasks(:call_jordan)
    assert existing.complete!
    assert existing.reload.done?
  end

  test "complete! and reopen!" do
    task = tasks(:call_jordan)
    task.complete!
    assert task.reload.done?
    assert_includes Task.done, task
    task.reopen!
    assert_not task.reload.done?
    assert_includes Task.open, task
  end

  test "needs_attention lists open tasks that are overdue or due today" do
    assert_equal [ 401, 402 ], Task.needs_attention(TODAY).order(:id).pluck(:id)
    assert_equal [ 401 ], Task.needs_attention(Date.new(2026, 2, 9)).pluck(:id)
    assert_equal [], Task.needs_attention(Date.new(2026, 1, 31)).pluck(:id)
    assert_equal [ 401, 402, 405 ], Task.needs_attention(Date.new(2026, 2, 28)).order(:id).pluck(:id)
  end

  test "overdue and due_on_day split needs_attention" do
    assert_equal [ 401 ], Task.overdue(TODAY).pluck(:id)
    assert_equal [ 402 ], Task.due_on_day(TODAY).pluck(:id)
  end

  test "a completed task never needs attention" do
    assert_not_includes Task.needs_attention(Date.new(2027, 1, 1)), tasks(:kickoff)
  end

  test "overdue?, due_today? and days_overdue" do
    task = tasks(:call_jordan)
    assert task.overdue?(TODAY)
    assert_equal 9, task.days_overdue(TODAY)
    assert tasks(:send_quote).due_today?(TODAY)
    assert_not tasks(:kickoff).overdue?(TODAY)
  end

  test "to_cli_hash" do
    hash = tasks(:call_jordan).to_cli_hash
    assert_equal %i[id title due_on owner_id subject_type subject_id schedule_run_id template_key completed_at created_at updated_at], hash.keys
    assert_equal "2026-02-01", hash[:due_on]
    assert_equal "Deal", hash[:subject_type]
  end

  test "a deactivated member cannot be made the owner of a task, while existing tasks owned by someone deactivated later stay valid" do
    inactive = User.create!(name: "Former Member", email_address: "former-task@example.com", password: "password123", deactivated_at: 1.day.ago)

    created = Task.new(title: "Follow up", due_on: TODAY, owner: inactive)
    assert_not created.valid?
    assert_includes created.errors.full_messages, "Owner is deactivated"

    existing = tasks(:call_jordan)
    assert_not existing.update(owner: inactive)
    assert_includes existing.errors.full_messages, "Owner is deactivated"

    # Existing task owned by someone who is later deactivated stays valid on other edits
    member = users(:member)
    owned = Task.create!(title: "Owned before deactivation", due_on: TODAY, owner: member)
    member.update!(deactivated_at: Time.current)
    assert owned.reload.update(title: "Still editable after owner deactivated")
    assert owned.complete!
  end
end
