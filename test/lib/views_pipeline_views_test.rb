require "test_helper"

class ViewsPipelineViewsTest < ActiveSupport::TestCase
  setup do
    pipelines(:long).update!(pack_name: "trade")
    @trade = SavedView.create!(shared: true, record_type: "Deal", name: "Trade floor", pack_name: "trade")
    @on_step = SavedView.create!(shared: true, record_type: "Deal", name: "At step 1", pack_name: "other",
      filters: [ { "field" => "stage", "op" => "eq", "value" => "step-1" } ])
    @on_long = SavedView.create!(shared: true, record_type: "Deal", name: "Long ones", pack_name: "other",
      filters: [ { "field" => "pipeline", "op" => "eq", "value" => "long" } ])
    @mine = SavedView.create!(shared: false, created_by: users(:owner), record_type: "Deal", name: "My step 1",
      filters: [ { "field" => "stage", "op" => "eq", "value" => "step-1" } ])
    @views = [ @trade, @on_step, @on_long, @mine, saved_views(:high_value_deals), saved_views(:with_email) ]
  end

  test "a list for one pipeline leaves out views of another pack's pipeline; member views stay" do
    on_sales = Rapport::Views::PipelineViews.new(pipelines(:default)).offer(@views)
    assert_equal [ @mine, saved_views(:high_value_deals), saved_views(:with_email) ], on_sales

    on_long = Rapport::Views::PipelineViews.new(pipelines(:long)).offer(@views)
    assert_equal @views, on_long

    loaded = Rapport::Views::PipelineViews.new(pipelines(:default), pipelines: Pipeline.active.ordered.to_a).offer(@views)
    assert_equal on_sales, loaded
  end

  test "with no pipeline every view is offered" do
    assert_equal @views, Rapport::Views::PipelineViews.new(nil).offer(@views)
  end

  test "a pack's view opens in the pack's pipeline" do
    both = [ pipelines(:default), pipelines(:long) ]
    assert_equal pipelines(:long), Rapport::Views::PipelineViews.home_for(@trade, both)
    assert_nil Rapport::Views::PipelineViews.home_for(@trade, both.reverse)
    assert_nil Rapport::Views::PipelineViews.home_for(@mine, both)
    assert_nil Rapport::Views::PipelineViews.home_for(saved_views(:high_value_deals), both)
  end
end
