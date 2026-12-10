require "test_helper"

class PipelineTest < ActiveSupport::TestCase
  test "stages are ordered by position and keys are unique within a pipeline" do
    assert_equal %w[lead qualified proposal negotiation], pipelines(:default).stages.map(&:key)
    dup = pipelines(:default).stages.build(key: "lead", name: "Lead again", position: 9)
    assert_not dup.valid?
    assert pipelines(:long).stages.build(key: "lead", name: "Lead", position: 99).valid?
  end

  test "keys are unique and slug-shaped" do
    assert_not Pipeline.new(key: "default", name: "Again").valid?
    assert_not Pipeline.new(key: "Has Spaces", name: "Bad").valid?
  end

  test "next_stage and number" do
    assert_equal stages(:proposal), stages(:qualified).next_stage
    assert_nil stages(:negotiation).next_stage
    assert_equal 12, stages(:long_12).number
  end

  test "a hidden stage stays while it holds open deals and leaves the pickers once empty" do
    pipeline = pipelines(:default)
    assert_equal %w[lead qualified proposal negotiation], pipeline.visible_stages.map(&:key)

    stages(:proposal).update!(hidden: true)
    assert_equal %w[lead qualified negotiation], pipeline.reload.visible_stages.map(&:key)
    assert_equal stages(:negotiation), stages(:qualified).next_stage, "advancing skips an empty hidden stage"
    assert_equal %w[lead qualified proposal negotiation], pipeline.visible_stages(including: stages(:proposal)).map(&:key),
      "a deal's own stage is always offered"

    deals(:renewal).update!(stage: stages(:proposal))
    assert_equal %w[lead qualified proposal negotiation], pipeline.reload.visible_stages.map(&:key)
    assert_equal stages(:proposal), stages(:qualified).next_stage

    deals(:renewal).win!
    assert_equal %w[lead qualified negotiation], pipeline.reload.visible_stages.map(&:key), "closed deals do not keep it on the board"
    assert stages(:proposal).reload.persisted?
    assert_equal stages(:proposal), deals(:renewal).reload.stage, "nothing is deleted"
  end

  test "current is the first pipeline" do
    assert_equal pipelines(:default), Pipeline.current
  end

  test "ensure_default! is idempotent and current creates the default when none exists" do
    assert_no_difference -> { Stage.count } do
      Pipeline.ensure_default!
    end

    DealStageChange.delete_all
    Deal.delete_all
    Stage.delete_all
    Pipeline.delete_all
    pipeline = Pipeline.current
    assert_equal "default", pipeline.key
    assert_equal Pipeline::DEFAULT_STAGES.map(&:first), pipeline.stages.map(&:key)
    assert_no_difference -> { Pipeline.count } do
      Pipeline.ensure_default!
    end
  end

  test "the primary pipeline is the first active one; make_primary! moves a pipeline to the front" do
    long = pipelines(:long)
    long.make_primary!
    assert_equal long, Pipeline.current
    assert long.primary?
    assert_equal [ long, pipelines(:default) ], Pipeline.ordered.to_a

    pipelines(:default).make_primary!
    assert_equal pipelines(:default), Pipeline.current
  end

  test "archiving is refused while open deals use the pipeline, and for the last active pipeline" do
    long = pipelines(:long)
    error = assert_raises(ActiveRecord::RecordInvalid) { long.archive! }
    assert_match "still has 1 open deal", error.message
    assert long.reload.active?

    deals(:long_deal).win!(by: users(:owner))
    long.archive!
    assert long.archived?
    assert_equal pipelines(:default), Pipeline.current

    Deal.where(pipeline: pipelines(:default)).update_all(status: "lost", lost_reason: "Test", closed_at: Time.current)
    error = assert_raises(ActiveRecord::RecordInvalid) { pipelines(:default).archive! }
    assert_match "only active pipeline", error.message
  end

  test "an archived pipeline keeps its closed deals, takes no new ones, and can be restored" do
    long = pipelines(:long)
    deals(:long_deal).win!(by: users(:owner))
    long.archive!
    assert_equal long, deals(:long_deal).reload.pipeline
    assert_not_includes Pipeline.active, long

    deal = Deal.new(name: "New", contact: contacts(:maya), owner: users(:owner), stage: long.stages.first)
    assert_not deal.valid?
    assert_match "is archived", deal.errors.full_messages.to_sentence

    long.restore!
    assert deal.valid?, deal.errors.full_messages.to_sentence
  end
end

class StageProbabilityTest < ActiveSupport::TestCase
  test "a stage probability is a whole number from 0 to 100, or unset" do
    stage = stages(:lead)
    assert_nil stage.probability
    [ 0, 55, 100, nil ].each do |value|
      stage.probability = value
      assert stage.valid?, value.inspect
    end
    [ -1, 101, 12.5, "half" ].each do |value|
      stage.probability = value
      assert_not stage.valid?, value.inspect
    end
  end
end
