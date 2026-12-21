require "test_helper"

class RecordMergesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    @survivor = contacts(:jordan)
    @duplicate = Contact.create!(first_name: "Jordan", last_name: "Ellis", email: "Jordan@northstar.example",
      phone: "555-0999", notes: "Second card from the fair.", tag_list: "fair")
    @deal = Deal.create!(name: "Fair order", contact: @duplicate, owner: users(:member), pipeline: pipelines(:default), stage: stages(:lead))
  end

  test "the duplicate note on a new record links to the merge preview" do
    post contacts_path, params: { contact: { first_name: "Jordan", email: "jordan@northstar.example" } }
    created = Contact.last
    follow_redirect!
    assert_select ".duplicate-note a[href=?]", merge_contact_path(created, into: @survivor.id), text: "Merge into Jordan Ellis"
  end

  test "the show pages offer a merge" do
    get contact_path(@duplicate)
    assert_select "a.menu__item[href='#{merge_contact_path(@duplicate)}']", /Merge into another contact/
    get company_path(companies(:harbor))
    assert_select "a.menu__item[href='#{merge_company_path(companies(:harbor))}']", /Merge into another company/
  end

  test "without a survivor the page offers likely duplicates and a picker, and changes nothing" do
    get merge_contact_path(@duplicate)
    assert_response :success
    assert_select "a[data-merge-candidate='#{@survivor.id}'][href=?]", merge_contact_path(@duplicate, into: @survivor.id)
    assert_select "input#into[role='combobox']"
    assert_select "[data-merge-preview]", 0
    assert_select "form[action='#{merge_contact_path(@duplicate)}'][method='post']", 0
  end

  test "the preview shows each field side by side, what moves and the notes it adds" do
    get merge_contact_path(@duplicate, into: @survivor.id)
    assert_response :success
    assert_select "[data-merge-field='phone'] td", text: "555-0141"
    assert_select "[data-merge-field='phone'] td", text: "555-0999"
    assert_select "[data-merge-field='phone'] td", text: /goes into the notes/
    assert_select "[data-merge-moves] li", text: "1 deal"
    assert_select "[data-merge-moves] li", text: "Tags: fair"
    assert_select "[data-merge-notes]", text: /Phone: 555-0999\nSecond card from the fair\./
    assert_select "a[href=?]", merge_contact_path(@survivor, into: @duplicate.id), text: "Keep Jordan Ellis instead"
    assert_select "input[type=checkbox][name=confirm][required]"
    assert Contact.exists?(@duplicate.id)
  end

  test "merging needs the confirmation box" do
    assert_no_difference -> { Contact.count } do
      post merge_contact_path(@duplicate), params: { into: @survivor.id }
    end
    assert_redirected_to merge_contact_path(@duplicate, into: @survivor.id)
    assert_equal "Tick the box to confirm the merge.", flash[:alert]
  end

  test "a confirmed merge moves everything and lands on the survivor" do
    assert_difference -> { Contact.count }, -1 do
      post merge_contact_path(@duplicate), params: { into: @survivor.id, confirm: "1" }
    end
    assert_redirected_to contact_path(@survivor)
    assert_equal "Merged Jordan Ellis into Jordan Ellis.", flash[:notice]
    assert_equal @survivor, @deal.reload.contact
    follow_redirect!
    assert_select ".timeline, body", text: /Merged Jordan Ellis \(contact ##{@duplicate.id}\) into this contact/
    assert_equal users(:member), DomainEvent.where(event_type: "contact.merged").last.actor
  end

  test "a self-merge is refused" do
    get merge_contact_path(@survivor, into: @survivor.id)
    assert_select "[data-merge-preview]", 0
    assert_match "cannot be merged into itself", response.body

    assert_no_difference -> { Contact.count } do
      post merge_contact_path(@survivor), params: { into: @survivor.id, confirm: "1" }
    end
    assert_equal "A contact cannot be merged into itself", flash[:alert]
  end

  test "a company cannot be named as a contact's survivor" do
    post merge_contact_path(@duplicate), params: { into: companies(:northstar).id, confirm: "1" }
    assert Contact.exists?(@duplicate.id)
    assert_redirected_to merge_contact_path(@duplicate)
  end

  test "companies merge too, moving their contacts" do
    duplicate = Company.create!(name: "harbor books", phone: "555-0103")
    person = Contact.create!(first_name: "Quinn", company: duplicate)
    post merge_company_path(duplicate), params: { into: companies(:harbor).id, confirm: "1" }
    assert_redirected_to company_path(companies(:harbor))
    assert_not Company.exists?(duplicate.id)
    assert_equal companies(:harbor), person.reload.company
  end

  test "signed out, nothing merges" do
    sign_out
    post merge_contact_path(@duplicate), params: { into: @survivor.id, confirm: "1" }
    assert_redirected_to new_session_path
    assert Contact.exists?(@duplicate.id)
  end

  test "preview keeps chosen survivor in picker hidden input and has only one id=into element" do
    get merge_contact_path(@duplicate, into: @survivor.id)
    assert_response :success
    assert_select "input[type=hidden][name=into][id=into_value][value='#{@survivor.id}']", 1
    assert_select "#into", 1
  end

  test "preview shows stopped duplicate schedule and invalid custom field fallback" do
    schedule = TaskSchedule.create!(name: "Follow-up", steps: [ { "day" => 1, "title" => "Check in" } ])
    schedule.start_for!(@survivor, owner: users(:member), by: users(:member))
    schedule.start_for!(@duplicate, owner: users(:member), by: users(:member))

    field = CustomField.create!(record_type: "Contact", key: "old_source", label: "Old Source", field_type: "select", options: [ "Print", "Web" ])
    @duplicate.update!(custom_fields: { "old_source" => "Print" })
    field.update!(options: [ "Web" ])
    Current.clear_custom_fields_cache

    get merge_contact_path(@duplicate, into: @survivor.id)
    assert_response :success
    assert_select "[data-merge-moves]", text: /Follow-up/
    assert_select "[data-merge-field='custom.old_source'] td", text: /no longer valid/
    assert_select "[data-merge-notes]", text: /Old Source: Print/
  end

  test "merge timeline entry is visible on web and REST API with actor and system_entry" do
    post merge_contact_path(@duplicate), params: { into: @survivor.id, confirm: "1" }
    assert_redirected_to contact_path(@survivor)

    token = ApiToken.generate_for!(user: users(:member), name: "Timeline Check", access_level: "read_only")
    get "/api/v1/activities", params: { subject_type: "Contact", subject_id: @survivor.id },
      headers: { "Authorization" => "Bearer #{token.plaintext_token}" }
    assert_response :success
    rows = JSON.parse(response.body)["data"]
    merge_entry = rows.find { |a| a["system_entry"] && a["body"].include?("Merged Jordan Ellis (contact ##{@duplicate.id})") }
    assert_not_nil merge_entry
    assert_equal users(:member).id, merge_entry["user_id"]
    token.revoke!
  end

  test "old links to merged contacts and companies redirect to survivor on web, and report merged id on API and MCP" do
    post merge_contact_path(@duplicate), params: { into: @survivor.id, confirm: "1" }
    assert_redirected_to contact_path(@survivor)

    # Web redirect for contact
    get contact_path(@duplicate.id)
    assert_redirected_to contact_path(@survivor)
    assert_match(/merged into Jordan Ellis/, flash[:notice])

    # REST API problem document with survivor_id and survivor_url
    token = ApiToken.generate_for!(user: users(:member), name: "Merged Lookup", access_level: "read_only")
    get "/api/v1/contacts/#{@duplicate.id}", headers: { "Authorization" => "Bearer #{token.plaintext_token}" }
    assert_response :gone
    assert_equal "application/problem+json", response.media_type
    problem = JSON.parse(response.body)
    assert_equal "urn:rapport:problem:record_merged", problem["type"]
    assert_equal @survivor.id, problem["survivor_id"]
    assert_match(%r{/api/v1/contacts/#{@survivor.id}\z}, problem["survivor_url"])
    assert_includes problem["detail"], "merged into contact ##{@survivor.id}"

    # MCP get_record says merged into which id
    server = Rapport::Mcp::Server.build(actor: users(:member))
    tool = server.tools["get_record"]
    mcp_resp = tool.call(type: "contact", id: @duplicate.id, server_context: {})
    assert mcp_resp.error?
    assert_includes mcp_resp.content.first[:text], "merged into contact ##{@survivor.id}"

    # Company redirect and chained merge A -> B -> C
    comp_a = Company.create!(name: "Alpha A")
    comp_b = Company.create!(name: "Alpha B")
    comp_c = companies(:harbor)
    post merge_company_path(comp_a), params: { into: comp_b.id, confirm: "1" }
    post merge_company_path(comp_b), params: { into: comp_c.id, confirm: "1" }

    get company_path(comp_a.id)
    assert_redirected_to company_path(comp_c)
    assert_match(/merged into Harbor Books/, flash[:notice])

    # Erasing the survivor removes its map rows
    RecordErase.new(record: @survivor, by: users(:owner)).perform!(confirmation: "DELETE Jordan Ellis")
    assert_equal 0, MergedRecord.where(record_type: "Contact", merged_id: @duplicate.id).count
    get "/api/v1/contacts/#{@duplicate.id}", headers: { "Authorization" => "Bearer #{token.plaintext_token}" }
    assert_response :not_found
    token.revoke!
  end

  test "merge form uses submit-once and a second POST redirects to the survivor instead of 404" do
    get merge_contact_path(@duplicate, into: @survivor.id)
    assert_response :success
    assert_select "form[action='#{merge_contact_path(@duplicate)}'][method='post'][data-controller~='submit-once']"

    post merge_contact_path(@duplicate), params: { into: @survivor.id, confirm: "1" }
    assert_redirected_to contact_path(@survivor)

    # Second POST for the already-merged record redirects cleanly to survivor
    post merge_contact_path(@duplicate.id), params: { into: @survivor.id, confirm: "1" }
    assert_redirected_to contact_path(@survivor)
    assert_match(/already merged/, flash[:notice])
  end
end
