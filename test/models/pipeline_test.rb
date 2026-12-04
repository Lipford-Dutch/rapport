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

  test "current is the first pipeline" do
    assert_equal pipelines(:default), Pipeline.current
  end

  test "ensure_default! is idempotent and current creates the default when none exists" do
    assert_no_difference -> { Stage.count } do
      Pipeline.ensure_default!
    end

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
end
