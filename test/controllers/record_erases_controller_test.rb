require "test_helper"

class RecordErasesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:owner)
    @member = users(:member)
    @contact = Contact.create!(first_name: "Casey", last_name: "Morgan", email: "casey@example.com")
    @company = Company.create!(name: "Cedar Works")
    @deal = Deal.create!(
      name: "Cedar Patio Build", contact: @contact, company: @company,
      owner: @owner, pipeline: pipelines(:default), stage: stages(:lead)
    )
    @contact.activities.create!(kind: "call", body: "Initial inquiry", user: @owner)
    Task.create!(title: "Send quote", due_on: Date.current + 1, owner: @owner, subject: @contact)
  end

  test "owners see Erase permanently in the menu on contacts, companies, and deals" do
    sign_in_as(@owner)

    get contact_path(@contact)
    assert_select "a.menu__item--danger[href='#{erase_contact_path(@contact)}']", /Erase permanently/

    get company_path(@company)
    assert_select "a.menu__item--danger[href='#{erase_company_path(@company)}']", /Erase permanently/

    get deal_path(@deal)
    assert_select "a.menu__item--danger[href='#{erase_deal_path(@deal)}']", /Erase permanently/
  end

  test "regular members never see Erase permanently and receive 403 on GET and POST" do
    sign_in_as(@member)

    get contact_path(@contact)
    assert_select "a[href='#{erase_contact_path(@contact)}']", 0

    get company_path(@company)
    assert_select "a[href='#{erase_company_path(@company)}']", 0

    get deal_path(@deal)
    assert_select "a[href='#{erase_deal_path(@deal)}']", 0

    get erase_contact_path(@contact)
    assert_response :forbidden

    post erase_contact_path(@contact), params: { confirmation: "DELETE Casey Morgan" }
    assert_response :forbidden
    assert Contact.exists?(@contact.id)

    get erase_company_path(@company)
    assert_response :forbidden

    post erase_company_path(@company), params: { confirmation: "DELETE Cedar Works" }
    assert_response :forbidden
    assert Company.exists?(@company.id)

    get erase_deal_path(@deal)
    assert_response :forbidden

    post erase_deal_path(@deal), params: { confirmation: "DELETE Cedar Patio Build" }
    assert_response :forbidden
    assert Deal.exists?(@deal.id)
  end

  test "signed-out users are redirected to sign in with zero data loss" do
    get erase_contact_path(@contact)
    assert_redirected_to new_session_path

    post erase_contact_path(@contact), params: { confirmation: "DELETE Casey Morgan" }
    assert_redirected_to new_session_path
    assert Contact.exists?(@contact.id)
  end

  test "owner confirmation page shows exact impact counts and changes nothing" do
    sign_in_as(@owner)

    get erase_contact_path(@contact)
    assert_response :success
    assert_select "h1", text: "Erase Casey Morgan permanently"
    assert_select "[data-erase-unlinked] li", text: "1 deal"
    assert_select "[data-erase-deleted] li", text: "1 timeline entry"
    assert_select "[data-erase-deleted] li", text: "1 task"
    assert_select "code", text: "DELETE Casey Morgan"
    assert Contact.exists?(@contact.id)
  end

  test "blank or mismatched confirmation returns 422 with zero data loss" do
    sign_in_as(@owner)

    [ "", "Casey Morgan", "DELETE Wrong Name" ].each do |bad|
      assert_no_difference -> { Contact.count } do
        post erase_contact_path(@contact), params: { confirmation: bad }
      end
      assert_response :unprocessable_entity
      assert_match(/DELETE Casey Morgan/, flash[:alert])
    end
  end

  test "confirmed contact erase removes the contact and its unlinked deal still renders cleanly everywhere" do
    sign_in_as(@owner)

    assert_difference -> { Contact.count }, -1 do
      post erase_contact_path(@contact), params: { confirmation: "delete casey morgan" }
    end
    assert_redirected_to contacts_path
    assert_equal "Permanently erased Casey Morgan.", flash[:notice]
    assert_nil @deal.reload.contact_id

    # Verify the unlinked deal renders without error on show, edit, list, and board
    get deal_path(@deal)
    assert_response :success

    get edit_deal_path(@deal)
    assert_response :success

    get deals_path(sort: "contact", dir: "asc")
    assert_response :success
    assert_includes response.body, "Cedar Patio Build"

    get deal_board_path
    assert_response :success
    assert_includes response.body, "Cedar Patio Build"
  end

  test "confirmed company and deal erase work for owners" do
    sign_in_as(@owner)

    assert_difference -> { Company.count }, -1 do
      post erase_company_path(@company), params: { confirmation: "DELETE Cedar Works" }
    end
    assert_redirected_to companies_path
    assert_nil @deal.reload.company_id

    assert_difference -> { Deal.count }, -1 do
      post erase_deal_path(@deal), params: { confirmation: "DELETE Cedar Patio Build" }
    end
    assert_redirected_to deals_path
    assert_not Deal.exists?(@deal.id)
  end

  test "no REST API or MCP erase endpoint is exposed" do
    token = ApiToken.generate_for!(user: @owner, name: "Test Token", access_level: "read_write")
    headers = { "Authorization" => "Bearer #{token.plaintext_token}" }

    post "/api/v1/contacts/#{@contact.id}/erase", headers: headers, params: { confirmation: "DELETE Casey Morgan" }, as: :json
    assert_response :not_found

    delete "/api/v1/contacts/#{@contact.id}", headers: headers, as: :json
    assert_response :not_found

    assert Contact.exists?(@contact.id)

    server = Rapport::Mcp::Server.build(actor: @owner)
    tool_names = server.tools.keys.map(&:to_s)
    assert_empty tool_names.grep(/erase|delete_contact|delete_company|delete_deal/i)
    token.revoke!
  end

  test "GET /api/v1/events for a member token shows erased events happened without leaking personal data" do
    sign_in_as(@owner)
    contact = Contact.create!(
      first_name: "Sonia", last_name: "Vega", email: "sonia.vega@private.example",
      notes: "Highly private note 7788"
    )
    contact.activities.create!(kind: "call", body: "Private call body 7789", user: @owner)
    Task.create!(title: "Private task title 7790", due_on: Date.current + 1, owner: @owner, subject: contact)

    post erase_contact_path(contact), params: { confirmation: "DELETE Sonia Vega" }
    assert_redirected_to contacts_path

    member_token = ApiToken.generate_for!(user: @member, name: "Member Feed Token", access_level: "read_only")
    get "/api/v1/events", headers: { "Authorization" => "Bearer #{member_token.plaintext_token}" }
    assert_response :success

    body = response.body
    assert_not_includes body, "Sonia"
    assert_not_includes body, "sonia.vega@private.example"
    assert_not_includes body, "Highly private note 7788"
    assert_not_includes body, "Private call body 7789"
    assert_not_includes body, "Private task title 7790"

    events = JSON.parse(body)["data"]
    types = events.select { |e| e["subject_type"] == "Contact" && e["subject_id"] == contact.id }.map { |e| e["event_type"] }
    assert_includes types, "contact.created"
    assert_includes types, "contact.erased"
    member_token.revoke!
  end

  test "erase form uses submit-once and a second POST redirects to the list with a notice instead of 404" do
    sign_in_as(@owner)

    get erase_contact_path(@contact)
    assert_response :success
    assert_select "form[action='#{erase_contact_path(@contact)}'][method='post'][data-controller~='submit-once']"

    post erase_contact_path(@contact), params: { confirmation: "DELETE Casey Morgan" }
    assert_redirected_to contacts_path

    # Second POST for the already-erased contact redirects to list with notice
    post erase_contact_path(@contact.id), params: { confirmation: "DELETE Casey Morgan" }
    assert_redirected_to contacts_path
    assert_match(/already been erased/i, flash[:notice])
  end
end
