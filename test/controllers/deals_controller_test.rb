require "test_helper"

class DealsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "index shows open deals by default and filters by tab" do
    get deals_path
    assert_response :success
    assert_select "a.table__name", text: "Northstar renewal"
    assert_select "a.table__name", text: "Harbor spring order", count: 0
    assert_select "a.table__name", text: "Cedar Mill expansion", count: 0

    { "won" => "Harbor spring order", "lost" => "Northstar pilot", "archived" => "Cedar Mill expansion" }.each do |view, name|
      get deals_path(view: view)
      assert_response :success
      assert_select "a.table__name", text: name
      assert_select "a.table__name", text: "Northstar renewal", count: 0
    end
    assert_select ".chip--lost", count: 0

    get deals_path(view: "lost")
    assert_select ".chip--lost", text: /Lost/
  end

  test "index sorts by allow-listed columns and ignores the rest" do
    get deals_path(sort: "value", dir: "asc")
    assert_response :success
    assert_select "th[aria-sort='ascending'] a", text: /Value/
    names = css_select("a.table__name").map(&:text)
    assert_equal [ "Northstar renewal" ], names, "the list shows the primary pipeline's deals"

    get deals_path(pipeline: "long")
    assert_equal [ "Harbor catalog project" ], css_select("a.table__name").map(&:text)

    get deals_path(sort: "id; drop table deals", dir: "sideways", view: "nope")
    assert_response :success
  end

  test "index pages at 50" do
    52.times { |i| Deal.create!(name: format("Bulk %02d", i), contact: contacts(:maya), owner: users(:owner), stage: stages(:lead)) }
    get deals_path
    assert_select "a.table__name", count: 50
    get deals_path(page: 2)
    assert_select "a.table__name", count: 3
  end

  test "show renders the stage bar, tasks and timeline" do
    get deal_path(deals(:renewal))
    assert_response :success
    assert_select "h1", "Northstar renewal"
    assert_select ".stage-track__step", 4
    assert_select ".stage-track__step.is-passed", 1
    assert_select ".stage-track__step[aria-current='step']", 1
    assert_select "button", text: /Advance to Proposal/
    assert_select "button", text: /Mark as won/
    assert_select "#tasks_task_401", 0
    assert_select "#task_401"
    assert_select "#activity_502 .agent-meta", text: /Agent · Sam Chen/
  end

  test "the stage picker moves on change, keeps a Move button only without JavaScript, and skips empty hidden stages" do
    get deal_path(deals(:renewal))
    assert_select "form[data-controller='auto-submit'] select[name='stage_id'][data-action='change->auto-submit#submit']"
    assert_select "noscript input[type='submit'][value='Move']"
    assert_select ".stage-controls__won", text: /Mark as won/
    assert_select "summary.stage-controls__lost", text: /Mark as lost/

    stages(:proposal).update!(hidden: true)
    get deal_path(deals(:renewal))
    assert_select "select[name='stage_id'] option", 3
    assert_select ".stage-track__step", 3
    assert_select "button", text: /Advance to Negotiation/

    deals(:renewal).update!(stage: stages(:proposal))
    get deal_path(deals(:renewal))
    assert_select "select[name='stage_id'] option[selected]", text: "Proposal"
    assert_select ".stage-bar .meta", text: /Stage 3 of 4/

    get new_deal_path
    assert_select "select[name='deal[stage_id]'] option", text: "Proposal"
  end

  test "the stage bar scales to a 12-stage pipeline" do
    get deal_path(deals(:long_deal))
    assert_response :success
    assert_select ".stage-track__step", 12
    assert_select ".stage-track__step.is-passed", 2
    assert_select ".stage-track__step[aria-current='step']", 1
    assert_select ".stage-track__step[aria-current='step'] .sr-only", text: /Step 3/
    assert_select "select[name='stage_id'] option", 12
    assert_select "button", text: /Advance to Step 4/
    assert_select ".stage-bar .meta", text: /Stage 3 of 12/
  end

  test "a won deal shows its outcome and a reopen action, not the stage controls" do
    get deal_path(deals(:spring_order))
    assert_select ".stage-bar--won"
    assert_select ".stage-bar .chip--won"
    assert_select "button", text: /Reopen/
    assert_select "button", text: /Advance/, count: 0

    get deal_path(deals(:pilot))
    assert_select ".stage-bar--lost .stage-bar__outcome", text: /Chose another supplier/
  end

  test "new, create, edit, update" do
    get new_deal_path(contact_id: contacts(:maya).id)
    assert_response :success
    assert_select "input[type='hidden'][name='deal[contact_id]'][value='202']"
    assert_select "input[role='combobox'][id='deal_contact_id'][value='Maya Patel']"

    assert_difference -> { Deal.count }, 1 do
      post deals_path, params: { deal: { name: "Harbor reprint", contact_id: 202, value: "2500.75", owner_id: 2, stage_id: stages(:proposal).id } }
    end
    deal = Deal.order(:id).last
    assert_redirected_to deal_path(deal)
    assert_equal companies(:harbor), deal.company
    assert_equal BigDecimal("2500.75"), deal.value

    get edit_deal_path(deal)
    assert_response :success
    patch deal_path(deal), params: { deal: { name: "Harbor reprint, phase 2", stage_id: stages(:lead).id } }
    assert_redirected_to deal_path(deal)
    assert_equal "Harbor reprint, phase 2", deal.reload.name
    assert_equal stages(:proposal), deal.stage, "edit does not move stages"
  end

  test "create and update re-render with errors" do
    assert_no_difference -> { Deal.count } do
      post deals_path, params: { deal: { name: "", contact_id: 202, stage_id: stages(:lead).id } }
    end
    assert_response :unprocessable_entity

    patch deal_path(deals(:renewal)), params: { deal: { value: "-5" } }
    assert_response :unprocessable_entity
  end

  test "the inline owner editor requires an owner and saves a reassignment" do
    deal = deals(:renewal)
    frame = "inline_owner_id_deal_#{deal.id}"
    get edit_deal_path(deal, field: "owner_id"), headers: { "Turbo-Frame" => frame }
    assert_response :success
    assert_select "turbo-frame##{frame} select#deal_owner_id[required]" do
      assert_select "option[selected][value='#{deal.owner_id}']"
      assert_select "option[value='#{users(:member).id}']"
      assert_select "option[value='']", count: 0
    end

    patch deal_path(deal), params: { inline_field: "owner_id", deal: { owner_id: "" } }
    assert_response :unprocessable_entity
    assert_select "select#deal_owner_id[required] option[value='']"
    assert_equal users(:owner), deal.reload.owner

    patch deal_path(deal), params: { inline_field: "owner_id", deal: { owner_id: users(:member).id } }
    assert_redirected_to deal_path(deal)
    assert_equal users(:member), deal.reload.owner
  end

  test "archive and restore" do
    deal = deals(:renewal)
    patch archive_deal_path(deal)
    assert_redirected_to deal_path(deal)
    assert deal.reload.archived?
    patch restore_deal_path(deal)
    assert_redirected_to deal_path(deal)
    assert_not deal.reload.archived?
  end

  test "board move endpoint succeeds on a deal lacking a newly-added required custom field" do
    deal = deals(:renewal)
    CustomField.create!(
      record_type: "Deal",
      key: "approval_ref",
      label: "Approval ref",
      field_type: "text",
      required: true
    )

    patch deal_board_move_path(deal), params: { stage_id: stages(:proposal).id }
    assert_redirected_to deal_board_path
    assert_equal stages(:proposal), deal.reload.stage
  end

  test "supports custom fields, tags, inline edit, custom columns, sorting, and tag filter across tabs" do
    deal = deals(:renewal)

    get edit_deal_path(deal, field: "custom:deal_priority")
    assert_response :success
    assert_select "turbo-frame[id='inline_custom:deal_priority_deal_#{deal.id}']"

    patch deal_path(deal), params: {
      inline_field: "custom:deal_priority",
      deal: { custom_fields: { deal_priority: "InvalidPriority" } }
    }
    assert_response :unprocessable_entity

    patch deal_path(deal), params: {
      inline_field: "custom:deal_priority",
      deal: { custom_fields: { deal_priority: "Urgent" } }
    }
    assert_redirected_to deal_path(deal)
    assert_equal "Urgent", deal.reload.custom_value(:deal_priority)

    get deals_path(view: "open", cols: [ "deal_priority" ], sort: "custom:deal_priority", dir: "desc", tag: "vip")
    assert_response :success
    assert_select ".chip--filter", text: /Tag is vip/
    assert_select "th", text: /Priority/
    assert_select "a.table__name", text: "Northstar renewal"
    assert_select "a.table__name", text: "Harbor catalog project", count: 0

    get deals_path(view: "won", cols: [ "deal_priority" ], tag: "vip")
    assert_response :success
    assert_select ".chip--filter", text: /Tag is vip/
  end
end

class DealsPipelinesTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "the new-deal form offers only the chosen pipeline's stages and creates the deal there" do
    get new_deal_path(pipeline: "long")
    assert_select "#deal_stage_id option", count: 12
    assert_select "#deal_stage_id option", text: "Lead", count: 0

    post deals_path, params: { deal: { name: "Catalog reprint", contact_id: contacts(:maya).id, stage_id: stages(:long_1).id } }
    assert_equal "long", Deal.find_by!(name: "Catalog reprint").pipeline.key
  end

  test "a saved view remembers the pipeline it was saved from and opens on it" do
    get deals_path(pipeline: "long")
    assert_select "a[href*='#{CGI.escape('pipeline')}=long']", text: /Save view/

    get new_saved_view_path(record_type: "Deal", pipeline: "long")
    assert_select "select[name='saved_view[filters][][field]'] option[selected][value='pipeline']"

    post saved_views_path, params: { saved_view: { record_type: "Deal", name: "Long open",
      filters: [ { field: "pipeline", op: "eq", value: "long" }, { field: "status", op: "eq", value: "open" } ] } }
    assert_redirected_to deals_path(saved_view: "long_open", pipeline: "long")
    get deals_path(saved_view: "long_open")
    assert_select "a.table__name", text: "Harbor catalog project"
    assert_select ".page-heading select#pipeline-picker option[selected]", text: "Long pipeline"
  end

  test "a view's lost reason, status and closing date columns show on the list" do
    deals(:renewal).lose!(reason: "Budget cut", by: users(:owner))
    SavedView.create!(shared: true, record_type: "Deal", key: "lost_why", name: "Lost why",
      filters: [ { "field" => "status", "op" => "eq", "value" => "lost" } ], columns: %w[status lost_reason closed_at])
    get deals_path(saved_view: "lost_why")
    assert_select "th", text: "Lost reason"
    assert_select "td[data-label='Lost reason']", text: "Budget cut"
    assert_select "td[data-label='Status']", text: "Lost"
    assert_select "th", text: "Closed"
  end
end
