require "test_helper"

class DealRottingTest < ActiveSupport::TestCase
  # renewal: open, in Qualified, last activity 2026-01-21 14:02 UTC.
  # long_deal: open, in Step 3, no activity, created 2026-01-19 10:00 UTC.
  setup do
    @renewal = deals(:renewal)
    @long = deals(:long_deal)
  end

  test "a stage without rotting_days never rots" do
    assert_not @renewal.rotting?(Date.new(2027, 1, 1))
    assert_empty Deal.rotting(Date.new(2027, 1, 1))
  end

  test "a deal rots once more than rotting_days have passed since its last activity" do
    stages(:qualified).update!(rotting_days: 5)
    @renewal.reload

    assert_equal 5, @renewal.days_since_activity(Date.new(2026, 1, 26))
    assert_not @renewal.rotting?(Date.new(2026, 1, 26))
    assert_not_includes Deal.rotting(Date.new(2026, 1, 26)), @renewal

    assert_equal 6, @renewal.days_since_activity(Date.new(2026, 1, 27))
    assert @renewal.rotting?(Date.new(2026, 1, 27))
    assert_not @renewal.badly_rotting?(Date.new(2026, 1, 27))
    assert_equal [ @renewal ], Deal.rotting(Date.new(2026, 1, 27)).to_a

    assert @renewal.badly_rotting?(Date.new(2026, 1, 31))
  end

  test "a deal with no activity counts from when it was created" do
    stages(:long_3).update!(rotting_days: 3)
    @long.reload
    assert_nil @long.last_activity_at
    assert_equal 4, @long.days_since_activity(Date.new(2026, 1, 23))
    assert @long.rotting?(Date.new(2026, 1, 23))
    assert_includes Deal.rotting(Date.new(2026, 1, 23)), @long
    assert_not_includes Deal.rotting(Date.new(2026, 1, 22)), @long
  end

  test "a new activity resets the clock" do
    stages(:qualified).update!(rotting_days: 5)
    travel_to Time.utc(2026, 2, 10, 12) do
      assert @renewal.reload.rotting?
      @renewal.activities.create!(kind: "call", body: "Checked in", user: users(:owner))
      assert_not @renewal.reload.rotting?
      assert_not_includes Deal.rotting, @renewal
    end
  end

  test "won, lost and archived deals never rot" do
    stages(:lead).update!(rotting_days: 1)
    stages(:proposal).update!(rotting_days: 1)
    today = Date.new(2027, 1, 1)
    [ deals(:spring_order), deals(:pilot), deals(:archived_deal) ].each do |deal|
      assert_not deal.reload.rotting?(today), deal.name
    end
    assert_empty Deal.rotting(today)
  end

  test "rotting_days is a whole number of days from 1, or unset" do
    stage = stages(:lead)
    [ 1, 30, Stage::MAX_ROTTING_DAYS, nil ].each do |value|
      stage.rotting_days = value
      assert stage.valid?, value.inspect
    end
    [ 0, -3, 2.5, "week", Stage::MAX_ROTTING_DAYS + 1 ].each do |value|
      stage.rotting_days = value
      assert_not stage.valid?, value.inspect
    end
  end
end
