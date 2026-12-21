require "test_helper"

class BulkEditsControllerTest < ActionDispatch::IntegrationTest
  test "requires authentication" do
    post bulk_edit_path(record_type: "contacts"), params: { ids: [ contacts(:maya).id ], bulk_action: "archive" }
    assert_redirected_to new_session_path
    assert_not contacts(:maya).reload.archived?
  end

  test "tags the picked contacts and returns to the list it came from" do
    sign_in_as(users(:member))

    post bulk_edit_path(record_type: "contacts"), params: {
      ids: [ contacts(:jordan).id, contacts(:maya).id ], bulk_action: "add_tag", tag: "Spring",
      return_to: "/contacts?sort=name&dir=asc"
    }

    assert_redirected_to "/contacts?sort=name&dir=asc"
    assert_equal 303, response.status
    assert_equal "2 contacts tagged.", flash[:notice]
    assert_nil flash[:alert]
    assert_includes contacts(:maya).reload.tag_names, "spring"
    assert_includes contacts(:jordan).reload.tag_names, "spring"
  end

  test "keeps only the path of the return address" do
    sign_in_as(users(:owner))

    post bulk_edit_path(record_type: "companies"), params: {
      ids: [ companies(:harbor).id ], bulk_action: "archive", return_to: "https://evil.example/companies?page=2"
    }
    assert_redirected_to "/companies?page=2"
    assert companies(:harbor).reload.archived?

    post bulk_edit_path(record_type: "companies"), params: {
      ids: [ companies(:harbor).id ], bulk_action: "restore", return_to: "//evil.example/companies"
    }
    assert_redirected_to "/companies"
    assert_not companies(:harbor).reload.archived?

    post bulk_edit_path(record_type: "companies"), params: { ids: [ companies(:harbor).id ], bulk_action: "restore", return_to: "javascript:alert(1)" }
    assert_redirected_to "/companies"
  end

  test "moves deals and names the ones a rule skipped" do
    sign_in_as(users(:owner))

    post bulk_edit_path(record_type: "deals"), params: {
      ids: [ deals(:renewal).id, deals(:pilot).id ], bulk_action: "move_stage", stage_id: stages(:negotiation).id,
      return_to: "/deals"
    }

    assert_redirected_to "/deals"
    assert_equal "1 deal moved; 1 deal skipped.", flash[:notice]
    assert_match(/\ASkipped: Northstar pilot: Stage cannot change while the deal is lost/, flash[:alert])
    assert_equal stages(:negotiation), deals(:renewal).reload.stage
    assert_equal stages(:lead), deals(:pilot).reload.stage
  end

  test "lists at most a few skipped records" do
    sign_in_as(users(:owner))
    lost = 7.times.map do |i|
      Deal.create!(name: "Lost #{i}", contact: contacts(:maya), owner: users(:owner), pipeline: pipelines(:default),
                   stage: stages(:lead), status: "lost", lost_reason: "Price", closed_at: Time.current)
    end

    post bulk_edit_path(record_type: "deals"), params: { ids: lost.map(&:id), bulk_action: "move_stage", stage_id: stages(:proposal).id }

    assert_redirected_to "/deals"
    assert_equal "7 deals skipped.", flash[:notice]
    assert_match(/and 2 more\z/, flash[:alert])
  end

  test "changes the owner of deals" do
    sign_in_as(users(:member))

    post bulk_edit_path(record_type: "deals"), params: {
      ids: [ deals(:renewal).id ], bulk_action: "change_owner", owner_id: users(:member).id
    }

    assert_equal "1 deal reassigned.", flash[:notice]
    assert_equal users(:member), deals(:renewal).reload.owner
  end

  test "an invalid request changes nothing and says why" do
    sign_in_as(users(:owner))

    post bulk_edit_path(record_type: "contacts"), params: { bulk_action: "archive", return_to: "/contacts?archived=1" }
    assert_redirected_to "/contacts?archived=1"
    assert_equal "Select at least one contact.", flash[:alert]

    post bulk_edit_path(record_type: "contacts"), params: { ids: [ contacts(:maya).id ], bulk_action: "move_stage", stage_id: stages(:lead).id }
    assert_match "Choose what to do", flash[:alert]
    assert_not contacts(:maya).reload.archived?
  end

  test "only contacts, companies and deals can be changed in bulk" do
    sign_in_as(users(:owner))

    post "/bulk/users", params: { ids: [ users(:member).id ], bulk_action: "archive" }
    assert_response :not_found
  end

  test "the lists render the bar and a checkbox for every row" do
    sign_in_as(users(:owner))

    get contacts_path
    assert_response :success
    assert_select "form#bulk-form-contacts[action='/bulk/contacts'][hidden]"
    assert_select "input.bulk-check[name='ids[]'][form='bulk-form-contacts']", count: Contact.active.count
    assert_select "#bulk_action_contacts option[value='archive']"
    assert_select "#bulk_action_contacts option[value='restore']", count: 0
    assert_select "#bulk_action_contacts option[value='change_owner']"
    assert_select "#bulk_action_contacts option[value='move_stage']", count: 0

    get contacts_path(archived: "1")
    assert_select "#bulk_action_contacts option[value='restore']"
    assert_select "#bulk_action_contacts option[value='archive']", count: 0

    get companies_path
    assert_select "input.bulk-check[name='ids[]'][form='bulk-form-companies']", count: Company.active.count

    get deals_path
    assert_select "#bulk_action_deals option[value='change_owner']"
    assert_select "#bulk_action_deals option[value='move_stage']"
    assert_select "#bulk_owner_deals option", count: User.active.count
    assert_select "#bulk_owner_deals option[value='#{users(:deactivated_member).id}']", count: 0
    assert_select "#bulk_stage_deals option", count: pipelines(:default).offered_stages.size
    assert_select "input.bulk-check[name='ids[]'][value='#{deals(:renewal).id}']"
  end
end
