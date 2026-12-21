require "test_helper"

# A pipeline made in the app: no pack, a key from its name, its first stages.
class PipelineInAppTest < ActiveSupport::TestCase
  test "takes a unique key from its name, goes last, belongs to no pack and gets its first stages" do
    pipeline = Pipeline.create!(name: "  Long Pipeline  ", first_stage_names: [ "New", " Quoted ", "", "Signed" ])
    assert_equal "long_pipeline", pipeline.key
    assert_equal "Long Pipeline", pipeline.name
    assert_nil pipeline.pack_name
    assert_equal 2, pipeline.position
    assert_equal %w[new quoted signed], pipeline.stages.map(&:key)
    assert_equal %w[New Quoted Signed], pipeline.stages.map(&:name)

    again = Pipeline.create!(name: "Long pipeline", first_stage_names: [ "One" ])
    assert_equal "long_pipeline_2", again.key
    assert_equal "long_pipeline_3", Pipeline.create!(name: "Long  pipeline", first_stage_names: [ "One" ]).key
    assert_equal "default_2", Pipeline.create!(name: "Default", first_stage_names: [ "One" ]).key
    assert_equal "pipeline", Pipeline.create!(name: "!!!", first_stage_names: [ "One" ]).key
  end

  test "needs a name and at least one stage, each one short enough" do
    pipeline = Pipeline.new(name: "", first_stage_names: [ " " ])
    assert_not pipeline.save
    assert_includes pipeline.errors.full_messages, "Name can't be blank"
    assert_includes pipeline.errors.full_messages, "Give it at least one stage"

    long = Pipeline.new(name: "Renewals", first_stage_names: [ "x" * (ApplicationRecord::SHORT_TEXT_MAX + 1) ])
    assert_not long.save
    assert_match "too long", long.errors.full_messages.to_sentence
    assert_equal 0, Pipeline.where(name: "Renewals").count
  end

  test "renaming keeps the key" do
    pipeline = Pipeline.create!(name: "Renewals", first_stage_names: [ "Due" ])
    pipeline.update!(name: "Contract renewals")
    assert_equal "renewals", pipeline.reload.key
  end
end
