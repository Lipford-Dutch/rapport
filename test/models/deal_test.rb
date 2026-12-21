require "test_helper"

class DealTest < ActiveSupport::TestCase
  setup do
    @deal = deals(:renewal)
    @user = users(:owner)
  end

  def new_deal(**attrs)
    Deal.new({ name: "New deal", contact: contacts(:jordan), owner: @user, stage: stages(:lead) }.merge(attrs))
  end

  test "a new deal takes its pipeline from its stage and its company from its contact" do
    deal = new_deal
    assert deal.save
    assert_equal pipelines(:default), deal.pipeline
    assert_equal companies(:northstar), deal.company
    assert deal.open?
    assert_equal 0, deal.value
  end

  test "requires a name, a contact, an owner and a stage" do
    deal = Deal.new
    assert_not deal.valid?
    %i[name contact owner stage].each { |attr| assert deal.errors.key?(attr), "expected an error on #{attr}" }
  end

  test "value is a decimal, never negative" do
    deal = new_deal(value: "1234.56")
    assert deal.save
    assert_equal BigDecimal("1234.56"), deal.reload.value
    assert_not new_deal(value: -1).valid?
  end

  test "a stage must belong to the deal's pipeline" do
    @deal.stage = stages(:long_1)
    assert_not @deal.valid?
    assert_match "must belong to the Sales pipeline", @deal.errors[:stage].first
  end

  test "advance! moves to the next stage and records a system entry" do
    assert_difference -> { @deal.activities.count }, 1 do
      @deal.advance!(by: @user)
    end
    assert_equal stages(:proposal), @deal.reload.stage
    entry = @deal.activities.first
    assert entry.system_entry
    assert_equal "Moved from Qualified to Proposal", entry.body
    assert_equal @user, entry.user
  end

  test "advance! on the last stage fails" do
    @deal.move_to!(stages(:negotiation), by: @user)
    assert_raises(ActiveRecord::RecordInvalid) { @deal.advance!(by: @user) }
    assert_includes @deal.errors[:stage], "is already the last stage"
  end

  test "move_to! a stage in another pipeline fails and leaves the deal where it was" do
    assert_no_difference -> { Activity.count } do
      assert_raises(ActiveRecord::RecordInvalid) { @deal.move_to!(stages(:long_2), by: @user) }
    end
    assert_equal stages(:qualified), @deal.stage
    assert_equal stages(:qualified), @deal.reload.stage
  end

  test "move_to! the current stage is a no-op" do
    assert_no_difference -> { Activity.count } do
      @deal.move_to!(stages(:qualified), by: @user)
    end
  end

  test "win! sets status and closed_at" do
    freeze_time do
      @deal.win!(by: @user)
      assert @deal.reload.won?
      assert_equal Time.current, @deal.closed_at
    end
    assert_equal "Marked as won", @deal.activities.first.body
  end

  test "lose! requires a reason" do
    assert_raises(ActiveRecord::RecordInvalid) { @deal.lose!(reason: " ", by: @user) }
    assert @deal.open?
    assert @deal.reload.open?

    @deal.lose!(reason: "Budget cut", by: @user)
    assert @deal.reload.lost?
    assert_equal "Budget cut", @deal.lost_reason
    assert_equal "Marked as lost: Budget cut", @deal.activities.first.body
  end

  test "a won or lost deal cannot change stage until reopened" do
    won = deals(:spring_order)
    assert_raises(ActiveRecord::RecordInvalid) { won.move_to!(stages(:negotiation), by: @user) }
    assert_match "reopen it first", won.errors[:stage].first
    assert_raises(ActiveRecord::RecordInvalid) { deals(:pilot).advance!(by: @user) }

    won.reopen!(by: @user)
    assert won.reload.open?
    assert_nil won.closed_at
    won.move_to!(stages(:negotiation), by: @user)
    assert_equal stages(:negotiation), won.reload.stage
  end

  test "a closed deal cannot be closed again" do
    assert_raises(ActiveRecord::RecordInvalid) { deals(:spring_order).lose!(reason: "x", by: @user) }
    assert_raises(ActiveRecord::RecordInvalid) { deals(:pilot).win!(by: @user) }
  end

  test "reopening a lost deal clears the reason" do
    lost = deals(:pilot)
    lost.reopen!(by: @user)
    assert_nil lost.reload.lost_reason
  end

  test "status scopes" do
    assert_equal [ 301, 304, 305 ], Deal.open.order(:id).pluck(:id)
    assert_equal [ 302 ], Deal.won.pluck(:id)
    assert_equal [ 303 ], Deal.lost.pluck(:id)
  end

  test "without_next_task lists open, active deals with no open task" do
    assert_equal [ 305 ], Deal.without_next_task.order(:id).pluck(:id)

    tasks(:call_jordan).complete!
    assert_equal [ 301, 305 ], Deal.without_next_task.order(:id).pluck(:id)

    Task.create!(title: "Follow up", due_on: Date.new(2026, 3, 1), owner: @user, subject: deals(:long_deal))
    assert_equal [ 301 ], Deal.without_next_task.order(:id).pluck(:id)
  end

  test "sorted_by allow-lists columns" do
    assert_equal "updated_at", Deal.sort_column("drop table")
    assert_equal "desc", Deal.sort_direction("sideways")
    %w[name contact stage value owner closed_at updated_at].each do |col|
      assert Deal.sorted_by(col, "asc").to_a
    end
    assert_equal [ 305, 301, 304, 302, 303 ], Deal.sorted_by("value", "desc").pluck(:id)
  end

  test "to_cli_hash has a fixed key order and ISO 8601 UTC times" do
    hash = @deal.to_cli_hash
    assert_equal %i[id external_id name contact_id company_id value owner_id pipeline_id stage_id stage_key expected_close_on status closed_at lost_reason custom tags archived_at created_at updated_at last_activity_at], hash.keys
    assert_equal "4200.00", hash[:value]
    assert_equal "2026-01-22T10:00:00Z", hash[:updated_at]
  end

  test "reopening an open deal is refused and writes nothing on the timeline" do
    assert @deal.open?
    assert_no_difference -> { @deal.activities.count } do
      error = assert_raises(ActiveRecord::RecordInvalid) { @deal.reopen!(by: @user) }
      assert_match "is already open", error.message
    end
  end

  test "an archived deal cannot be moved, advanced, won, lost or reopened until it is restored" do
    deal = deals(:archived_deal)
    before = deal.attributes
    other = (deal.pipeline.stages.to_a - [ deal.stage ]).first

    assert_no_difference -> { deal.activities.count } do
      [
        -> { deal.move_to!(other, by: @user) },
        -> { deal.win!(by: @user) },
        -> { deal.lose!(reason: "Budget", by: @user) },
        -> { deal.reopen!(by: @user) }
      ].each do |action|
        error = assert_raises(ActiveRecord::RecordInvalid) { action.call }
        assert_match "archived; restore it first", error.message
      end
    end
    assert_equal before, deal.reload.attributes

    deal.restore!
    deal.move_to!(other, by: @user)
    assert_equal other, deal.reload.stage
  end

  test "an archived deal's stage and outcome cannot be changed by a plain save, but it can be edited and restored" do
    deal = deals(:archived_deal)
    other = (deal.pipeline.stages.to_a - [ deal.stage ]).first

    assert deal.move_to!(deal.stage, by: @user), "its own stage is a no-op, not an error"
    assert_not deal.update(stage: other)
    assert_includes deal.errors.full_messages, "This deal is archived; restore it first"
    assert_not deal.reload.update(status: "won", closed_at: Time.current)
    assert deal.reload.update(name: "Renamed while archived")

    deal.restore!
    assert deal.update(stage: other)
    deal.archive!
    assert deal.reload.archived?
  end

  test "value is bounded to decimal(14, 2) and refuses non-finite values" do
    deal = deals(:renewal)
    assert deal.update(value: Deal::MAX_VALUE)
    assert_equal BigDecimal("999999999999.99"), deal.reload.value

    [ BigDecimal("1000000000000.00"), "9" * 310, "1e400", Float::INFINITY, -Float::INFINITY, Float::NAN ].each do |bad|
      deal.value = bad
      assert_not deal.valid?, "expected #{bad.inspect} to be invalid"
      assert deal.errors[:value].any?, "expected value error for #{bad.inspect}"
    end
  end

  test "company_id must refer to an existing company on create and update, and blank clears it" do
    [ 99_999, -1, "abc" ].each do |bad_id|
      created = Deal.new(name: "Bad Co", contact: contacts(:jordan), owner: @user, stage: stages(:lead), company_id: bad_id)
      assert_not created.valid?, "create with company_id=#{bad_id.inspect}"
      assert_includes created.errors.full_messages, "Company must exist"

      deal = deals(:renewal)
      deal.company_id = bad_id
      assert_not deal.valid?, "update with company_id=#{bad_id.inspect}"
      assert_includes deal.errors.full_messages, "Company must exist"
    end

    deal = deals(:renewal)
    assert deal.update(company_id: "")
    assert_nil deal.reload.company_id
  end

  test "a deal saved before the limits can still be moved and archived; writing the field must fit" do
    deal = deals(:renewal)
    deal.update_columns(value: 5_000_000_000_000, name: "n" * 300)
    deal.reload
    other = (deal.pipeline.stages.to_a - [ deal.stage ]).first

    deal.move_to!(other, by: @user)
    deal.archive!
    assert deal.reload.archived?

    assert_not deal.update(value: 6_000_000_000_000)
    assert_includes deal.errors[:value], "is too large (the most is 999,999,999,999.99)"
    assert_not deal.reload.update(name: "m" * 201)
    assert deal.reload.update(name: "Short again", value: 10)
  end

  test "a deactivated member cannot be made the owner of a deal, while existing deals owned by someone deactivated later stay valid" do
    inactive = User.create!(name: "Former Rep", email_address: "former-deal@example.com", password: "password123", deactivated_at: 1.day.ago)

    created = Deal.new(name: "New Deal", contact: contacts(:jordan), owner: inactive, pipeline: pipelines(:default), stage: stages(:lead))
    assert_not created.valid?
    assert_includes created.errors.full_messages, "Owner is deactivated"

    existing = deals(:renewal)
    assert_not existing.update(owner: inactive)
    assert_includes existing.errors.full_messages, "Owner is deactivated"

    # Existing deal owned by someone who is later deactivated stays valid on other edits
    member = users(:member)
    owned = Deal.create!(name: "Owned before deactivation", contact: contacts(:jordan), owner: member, pipeline: pipelines(:default), stage: stages(:lead))
    member.update!(deactivated_at: Time.current)
    assert owned.reload.update(name: "Still editable after owner deactivated")
  end
end
