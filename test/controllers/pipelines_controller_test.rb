require "test_helper"

class PipelinesControllerTest < ActionDispatch::IntegrationTest
  test "only an owner archives or restores a pipeline" do
    sign_in_as(users(:member))
    patch archive_pipeline_path(pipelines(:long))
    assert_response :forbidden
    assert pipelines(:long).reload.active?
  end

  test "archiving is refused with a clear message while open deals use the pipeline" do
    sign_in_as(users(:owner))
    patch archive_pipeline_path(pipelines(:long))
    assert_redirected_to packs_path(anchor: "pipelines-heading")
    assert_equal "Long pipeline still has 1 open deal; mark them won or lost before archiving it", flash[:alert]
    assert pipelines(:long).reload.active?
  end

  test "an archived pipeline leaves the tabs and forms, its closed deals stay readable, and it can be restored" do
    sign_in_as(users(:owner))
    deals(:long_deal).win!(by: users(:owner))
    patch archive_pipeline_path(pipelines(:long))
    assert_equal "Archived Long pipeline.", flash[:notice]
    assert pipelines(:long).reload.archived?

    get deal_board_path
    assert_select ".pipeline-tabs", count: 0
    get new_deal_path(pipeline: "long")
    assert_select "#deal_stage_id option", text: "Step 1", count: 0
    get deals_path(pipeline: "long", view: "won")
    assert_select "a.table__name", text: "Harbor catalog project"
    assert_select ".pipeline-tabs a[aria-current='page']", text: "Long pipeline (archived)"
    get packs_path
    assert_select "#pipeline_2 .chip", text: "Archived"

    patch restore_pipeline_path(pipelines(:long))
    assert pipelines(:long).reload.active?
  end
end

class PipelineProbabilitiesControllerTest < ActionDispatch::IntegrationTest
  test "an owner sets and clears stage probabilities from the Packs page" do
    sign_in_as(users(:owner))
    get packs_path
    assert_select "input[name='probabilities[#{stages(:lead).id}]']"

    patch probabilities_pipeline_path(pipelines(:default)), params: {
      probabilities: { stages(:lead).id => "10", stages(:qualified).id => "40", stages(:proposal).id => "" }
    }
    assert_redirected_to packs_path(anchor: "pipeline_1")
    assert_equal [ 10, 40, nil, nil ], pipelines(:default).stages.reload.map(&:probability)

    patch probabilities_pipeline_path(pipelines(:default)), params: { probabilities: { stages(:lead).id => "150" } }
    assert_redirected_to packs_path(anchor: "pipeline_1")
    assert_match "Lead: probability", flash[:alert]
    assert_equal 10, stages(:lead).reload.probability
  end

  test "a member cannot set probabilities" do
    sign_in_as(users(:member))
    patch probabilities_pipeline_path(pipelines(:default)), params: { probabilities: { stages(:lead).id => "10" } }
    assert_response :forbidden
    assert_nil stages(:lead).reload.probability
  end
end

class PipelineRottingControllerTest < ActionDispatch::IntegrationTest
  test "an owner sets and clears rotting limits from the Packs page" do
    sign_in_as(users(:owner))
    get packs_path
    assert_select "input[name='rotting_days[#{stages(:lead).id}]']"

    patch rotting_pipeline_path(pipelines(:default)), params: {
      rotting_days: { stages(:lead).id => "7", stages(:qualified).id => "14", stages(:proposal).id => "" }
    }
    assert_redirected_to packs_path(anchor: "pipeline_1")
    assert_equal "Saved the rotting limits for #{pipelines(:default).name}.", flash[:notice]
    assert_equal [ 7, 14, nil, nil ], pipelines(:default).stages.reload.map(&:rotting_days)

    patch rotting_pipeline_path(pipelines(:default)), params: { rotting_days: { stages(:lead).id => "0" } }
    assert_match "Lead: rotting days", flash[:alert]
    assert_equal 7, stages(:lead).reload.rotting_days

    patch rotting_pipeline_path(pipelines(:default)), params: { rotting_days: { stages(:lead).id => "" } }
    assert_nil stages(:lead).reload.rotting_days
  end

  test "a member cannot set rotting limits" do
    sign_in_as(users(:member))
    patch rotting_pipeline_path(pipelines(:default)), params: { rotting_days: { stages(:lead).id => "7" } }
    assert_response :forbidden
    assert_nil stages(:lead).reload.rotting_days
  end
end

class DealRotBadgeTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:member)) }

  test "a rotting deal is flagged on the board, the deals list and its own page" do
    stages(:qualified).update!(rotting_days: 5)
    travel_to Time.utc(2026, 1, 27, 12) do
      get deal_board_path
      assert_select "#card_deal_301 .chip--rot.chip--attention", "Idle · 6d"
      get deals_path
      assert_select "td[data-label='Stage'] .chip--rot", "Idle · 6d"
      get deal_path(deals(:renewal))
      assert_select ".page-heading .chip--rot", "Idle · 6d"
    end
    travel_to Time.utc(2026, 2, 10, 12) do
      get deal_board_path
      assert_select "#card_deal_301 .chip--rot.chip--overdue", "Rotting · 20d"
    end
  end

  test "no badge when the stage has no limit or the deal is fresh" do
    travel_to Time.utc(2026, 2, 10, 12) do
      get deal_board_path
      assert_select ".chip--rot", 0
      stages(:qualified).update!(rotting_days: 30)
      get deals_path
      assert_select ".chip--rot", 0
    end
  end
end
