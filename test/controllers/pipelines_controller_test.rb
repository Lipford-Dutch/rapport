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
    assert_redirected_to pipelines_path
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
    assert_select ".pipeline-switch", count: 0
    get new_deal_path(pipeline: "long")
    assert_select "#deal_stage_id option", text: "Step 1", count: 0
    get deals_path(pipeline: "long", view: "won")
    assert_select "a.table__name", text: "Harbor catalog project"
    assert_select "select#pipeline-picker option[selected]", text: "Long pipeline (archived)"
    get pipelines_path
    assert_select "#pipeline_2 .chip", text: "Archived"

    patch restore_pipeline_path(pipelines(:long))
    assert pipelines(:long).reload.active?
  end
end

class PipelineStageEditorTest < ActionDispatch::IntegrationTest
  setup { @pipeline = pipelines(:default) }

  def stage_names = @pipeline.stages.reload.map(&:name)

  test "only an owner sees or uses the editor" do
    sign_in_as(users(:member))
    get root_path
    assert_select ".sidebar a[href='#{pipelines_path}']", 0

    get pipelines_path
    assert_response :forbidden
    patch pipeline_path(@pipeline), params: { stages: { stages(:lead).id => { name: "Hacked", probability: "10" } } }
    assert_response :forbidden
    assert_no_difference -> { Stage.count } do
      post pipeline_stages_path(@pipeline), params: { stage: { name: "Hacked" } }
      assert_response :forbidden
    end
    assert_equal [ "Lead", nil ], stages(:lead).reload.values_at(:name, :probability)
  end

  test "an owner finds it under Settings and from Packs" do
    sign_in_as(users(:owner))
    get packs_path
    assert_select ".settings-nav a[href='#{pipelines_path}']", text: "Pipelines"
    assert_select "main a[href='#{pipelines_path}']"
    get pipelines_path
    assert_select ".settings-nav a[aria-current='page']", text: "Pipelines"
    assert_select ".sidebar a[aria-current='page']", text: "Settings"
    assert_select "#pipeline_1 input[name='stages[11][name]'][value='Lead']"
    assert_select "#pipeline_1 .chip", text: "Main"
  end

  test "renames stages and sets and clears their probability and rotting days" do
    sign_in_as(users(:owner))
    patch pipeline_path(@pipeline), params: { stages: {
      stages(:lead).id => { name: "Enquiry", probability: "10", rotting_days: "7" },
      stages(:qualified).id => { name: "Qualified", probability: "40", rotting_days: "" }
    } }
    assert_redirected_to pipelines_path(anchor: "pipeline_1")
    assert_equal "Saved the stages of Sales pipeline.", flash[:notice]
    assert_equal [ "Enquiry", "lead", 10, 7 ], stages(:lead).reload.values_at(:name, :key, :probability, :rotting_days)
    assert_equal [ 40, nil ], stages(:qualified).reload.values_at(:probability, :rotting_days)

    patch pipeline_path(@pipeline), params: { stages: { stages(:lead).id => { name: "Enquiry", probability: "", rotting_days: "" } } }
    assert_equal [ nil, nil ], stages(:lead).reload.values_at(:probability, :rotting_days)
  end

  test "one bad value saves nothing and comes back with everything typed" do
    sign_in_as(users(:owner))
    [ { probability: "150" }, { probability: "12.5" }, { rotting_days: "0" }, { name: " " } ].each do |bad|
      patch pipeline_path(@pipeline), params: { stages: {
        stages(:lead).id => { name: "Enquiry", probability: "10" }, stages(:qualified).id => { name: "Qualified" }.merge(bad)
      } }
      assert_response :unprocessable_entity
      assert_select ".flash--alert", text: /\AQualified: /
      assert_select "input[name='stages[11][name]'][value='Enquiry']"
      assert_equal [ "Lead", nil ], stages(:lead).reload.values_at(:name, :probability)
    end
  end

  test "a stage of another pipeline, or anything but a form, is ignored" do
    sign_in_as(users(:owner))
    patch pipeline_path(@pipeline), params: { stages: { stages(:long_1).id => { name: "Hijacked" } }, hide: stages(:long_1).id }
    assert_redirected_to pipelines_path(anchor: "pipeline_1")
    assert_equal [ "Step 1", false ], stages(:long_1).reload.values_at(:name, :hidden)
    patch pipeline_path(@pipeline), params: { stages: "nonsense" }
    assert_redirected_to pipelines_path(anchor: "pipeline_1")
    patch pipeline_path(id: 999_999)
    assert_response :not_found
  end

  test "moves a stage up and down, keeping what was typed, and stops at the ends" do
    sign_in_as(users(:owner))
    patch pipeline_path(@pipeline), params: { move_up: stages(:proposal).id, stages: { stages(:lead).id => { name: "Enquiry" } } }
    assert_equal %w[Enquiry Proposal Qualified Negotiation], stage_names
    assert_equal "Moved Proposal up.", flash[:notice]
    patch pipeline_path(@pipeline), params: { move_down: stages(:lead).id }
    assert_equal %w[Proposal Enquiry Qualified Negotiation], stage_names
    patch pipeline_path(@pipeline), params: { move_up: stages(:proposal).id }
    patch pipeline_path(@pipeline), params: { move_down: stages(:negotiation).id }
    assert_equal %w[Proposal Enquiry Qualified Negotiation], stage_names

    get deal_board_path
    assert_equal %w[Proposal Enquiry Qualified Negotiation], css_select(".board-column h2").map(&:text)
  end

  test "adds a stage at the end with a key from its name" do
    sign_in_as(users(:owner))
    post pipeline_stages_path(@pipeline), params: { stage: { name: "Lead", probability: "90", rotting_days: "5" } }
    assert_redirected_to pipelines_path(anchor: "pipeline_1")
    added = @pipeline.stages.reload.last
    assert_equal [ "Lead", "lead_2", 90, 5 ], added.values_at(:name, :key, :probability, :rotting_days)

    post pipeline_stages_path(@pipeline), params: { stage: { name: "見積" } }
    assert_equal "stage", @pipeline.stages.reload.last.key

    post pipeline_stages_path(@pipeline), params: { stage: { name: "Kept", probability: "900" } }
    assert_response :unprocessable_entity
    assert_select "#pipeline_1 #new_stage_name_1[value='Kept']"
    assert_select "#pipeline_2 #new_stage_name_2[value]", 0
  end

  test "a hidden stage leaves the board and new deals once empty, but keeps the deals it has" do
    sign_in_as(users(:owner))
    patch pipeline_path(@pipeline), params: { hide: stages(:qualified).id }
    patch pipeline_path(@pipeline), params: { hide: stages(:proposal).id }
    assert stages(:qualified).reload.hidden?

    # Qualified still holds the renewal, so it keeps its lane; empty Proposal goes.
    get deal_board_path
    assert_equal %w[Lead Qualified Negotiation], css_select(".board-column h2").map(&:text)
    get new_deal_path
    assert_equal %w[Lead Qualified Negotiation], css_select("#deal_stage_id option").map(&:text)
    get deal_path(deals(:renewal))
    assert_response :success
    assert_select ".stage-bar .meta", text: /Qualified/

    deals(:renewal).move_to!(stages(:lead))
    get deal_board_path
    assert_equal %w[Lead Negotiation], css_select(".board-column h2").map(&:text)
    get new_deal_path
    assert_equal %w[Lead Negotiation], css_select("#deal_stage_id option").map(&:text)

    patch pipeline_path(@pipeline), params: { show: stages(:qualified).id }
    get new_deal_path
    assert_equal %w[Lead Qualified Negotiation], css_select("#deal_stage_id option").map(&:text)
  end

  test "the last stage showing cannot be hidden" do
    sign_in_as(users(:owner))
    %i[lead qualified proposal].each { |key| patch pipeline_path(@pipeline), params: { hide: stages(key).id } }
    patch pipeline_path(@pipeline), params: { hide: stages(:negotiation).id }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", text: "Negotiation: a pipeline needs at least one stage showing; show another one first."
    assert_not stages(:negotiation).reload.hidden?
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

  test "an owner adds a pipeline with its first stages; it belongs to no pack and opens on the board" do
    sign_in_as(users(:member))
    post pipelines_path, params: { pipeline: { name: "Renewals", stages: "Due\nQuoted" } }
    assert_response :forbidden

    sign_in_as(users(:owner))
    assert_difference -> { Pipeline.count } => 1, -> { Stage.count } => 2 do
      post pipelines_path, params: { pipeline: { name: "Renewals", stages: "Due\r\n\r\nQuoted\r\n" } }
    end
    pipeline = Pipeline.find_by!(key: "renewals")
    assert_redirected_to pipelines_path(anchor: "pipeline_#{pipeline.id}")
    assert_nil pipeline.pack_name
    assert_equal %w[Due Quoted], pipeline.stages.map(&:name)

    get deal_board_path(pipeline: "renewals")
    assert_select ".board-column", count: 2
    get pipelines_path
    assert_select "#pipeline_#{pipeline.id} .meta", text: /made in rapport/
  end

  test "a pipeline without a name or stages comes back with what was typed" do
    sign_in_as(users(:owner))
    assert_no_difference -> { Pipeline.count } do
      post pipelines_path, params: { pipeline: { name: "Renewals", stages: " \n " } }
    end
    assert_response :unprocessable_entity
    assert_select "[role='alert'], .flash", text: /at least one stage/
    assert_select "#pipeline_name[value='Renewals']"
  end

  test "renaming a pipeline keeps its key; a blank name is refused" do
    sign_in_as(users(:owner))
    patch pipeline_path(pipelines(:default)), params: { pipeline: { name: "New business" }, stages: {} }
    assert_equal "Saved New business and its stages.", flash[:notice]
    assert_equal [ "New business", "default" ], pipelines(:default).reload.values_at(:name, :key)

    patch pipeline_path(pipelines(:default)), params: { pipeline: { name: " " }, stages: {} }
    assert_response :unprocessable_entity
    assert_equal "New business", pipelines(:default).reload.name
  end

  test "an owner makes another pipeline the main one" do
    sign_in_as(users(:owner))
    patch make_primary_pipeline_path(pipelines(:long))
    assert_equal "Long pipeline is now the main pipeline.", flash[:notice]
    assert_equal pipelines(:long), Pipeline.current

    sign_in_as(users(:member))
    patch make_primary_pipeline_path(pipelines(:default))
    assert_response :forbidden
  end
end
