require "test_helper"

# The owner of a contact or company in the web app (form, inline edit, list,
# bulk change, inbound webhook settings), the REST API, HTTP MCP and Link previews.
class ContactCompanyOwnersTest < ActionDispatch::IntegrationTest
  include LinkTestHelper

  test "a new contact or company defaults to the member making it, who may choose None" do
    sign_in_as(users(:member))

    get new_contact_path
    assert_select "select#contact_owner_id option[selected][value='#{users(:member).id}']"
    assert_select "select#contact_owner_id option[value='']", text: "None"
    assert_select "select#contact_owner_id option[value='#{users(:deactivated_member).id}']", count: 0
    get new_company_path
    assert_select "select#company_owner_id option[selected][value='#{users(:member).id}']"

    post contacts_path, params: { contact: { first_name: "Ada" } }
    assert_equal users(:member), Contact.order(:id).last.owner, "a form without the field gets the member too"
    post contacts_path, params: { contact: { first_name: "Bo", owner_id: "" } }
    assert_nil Contact.order(:id).last.owner
    post companies_path, params: { company: { name: "Ada Works", owner_id: users(:owner).id } }
    assert_equal users(:owner), Company.order(:id).last.owner

    post companies_path, params: { company: { name: "Bo Works", owner_id: users(:deactivated_member).id } }
    assert_response :unprocessable_entity
    assert_match "Owner is deactivated", response.body
  end

  test "the rail shows the owner and edits it inline, None included" do
    sign_in_as(users(:owner))
    contact = contacts(:jordan)

    get contact_path(contact)
    assert_select "dt", text: "Owner"
    assert_select "turbo-frame#inline_owner_id_contact_#{contact.id} .inline-field--empty", text: "None"

    get edit_contact_path(contact, field: "owner_id")
    assert_select "turbo-frame#inline_owner_id_contact_#{contact.id} select#contact_owner_id:not([required]) option[value='']", text: "None"

    patch contact_path(contact), params: { inline_field: "owner_id", contact: { owner_id: users(:member).id } }
    assert_equal users(:member), contact.reload.owner
    get contact_path(contact)
    assert_select "turbo-frame#inline_owner_id_contact_#{contact.id}", text: /#{users(:member).name}/

    patch contact_path(contact), params: { inline_field: "owner_id", contact: { owner_id: users(:deactivated_member).id } }
    assert_response :unprocessable_entity
    assert_select ".hint", text: "is deactivated"

    company = companies(:northstar)
    patch company_path(company), params: { inline_field: "owner_id", company: { owner_id: users(:member).id } }
    get company_path(company)
    assert_select "turbo-frame#inline_owner_id_company_#{company.id}", text: /#{users(:member).name}/
  end

  test "lists show, sort and filter by owner, and change it in bulk" do
    sign_in_as(users(:owner))
    contacts(:jordan).update!(owner: users(:member))

    get contacts_path(cols: %w[name owner], sort: "owner", dir: "desc")
    assert_response :success
    assert_select "th a", text: "Owner"
    assert_select "td[data-label='Owner']", text: users(:member).name
    assert_select "#bulk_owner_contacts option", count: User.active.count

    get contacts_path(f: [ "owner|eq|@me" ])
    assert_select ".chip--filter", text: /Owner is me/

    ids = [ contacts(:jordan).id, contacts(:maya).id ]
    post bulk_edit_path(record_type: "contacts"), params: { ids: ids, bulk_action: "change_owner", owner_id: users(:owner).id }
    assert_equal "2 contacts reassigned.", flash[:notice]
    assert_equal [ users(:owner).id ], Contact.where(id: ids).distinct.pluck(:owner_id)

    post bulk_edit_path(record_type: "companies"), params: { ids: [ companies(:northstar).id ], bulk_action: "change_owner", owner_id: users(:member).id }
    assert_equal "1 company reassigned.", flash[:notice]
    assert_equal users(:member), companies(:northstar).reload.owner
  end

  test "an inbound webhook's settings name its default owner" do
    sign_in_as(users(:owner))
    hook = InboundWebhook.create!(name: "Web")
    get inbound_webhooks_path
    assert_select "select#inbound_webhook_default_owner_id"
    assert_select "select##{ActionView::RecordIdentifier.dom_id(hook, :default_owner_id)}"

    patch inbound_webhook_path(hook), params: { inbound_webhook: { default_owner_id: users(:member).id } }
    assert_equal users(:member), hook.reload.default_owner
  end

  test "the REST API reads and writes owner_id and documents it" do
    token = ApiToken.generate_for!(user: users(:owner), name: "Owner test", access_level: "read_write").plaintext_token
    headers = { "Authorization" => "Bearer #{token}", "Accept" => "application/json", "Content-Type" => "application/json" }

    post "/api/v1/contacts", params: JSON.generate({ first_name: "Ada" }), headers: headers
    assert_response :created
    id = response.parsed_body.dig("data", "id")
    assert_nil response.parsed_body.dig("data", "owner_id")

    patch "/api/v1/contacts/#{id}", params: JSON.generate({ owner_id: users(:member).id }), headers: headers
    assert_response :success
    assert_equal users(:member).id, response.parsed_body.dig("data", "owner_id")

    post "/api/v1/companies", params: JSON.generate({ name: "Ada Works", owner_id: users(:deactivated_member).id }), headers: headers
    assert_response :unprocessable_content

    get "/api/v1/openapi.json", headers: headers
    schemas = response.parsed_body.dig("components", "schemas")
    %w[Contact ContactInput Company CompanyInput].each do |name|
      assert schemas.dig(name, "properties", "owner_id"), "#{name} documents owner_id"
    end
  end

  test "HTTP MCP sets an owner as stdio does" do
    token = ApiToken.generate_for!(user: users(:owner), name: "MCP", access_level: "read_write").plaintext_token
    body = { jsonrpc: "2.0", id: 1, method: "tools/call",
             params: { name: "create_record", arguments: { type: "contact", fields: { first_name: "Ada", owner_id: users(:member).id } } } }
    post "/mcp", params: JSON.generate(body), headers: { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json",
                                                       "Accept" => "application/json, text/event-stream" }
    result = JSON.parse(JSON.parse(response.body).dig("result", "content", 0, "text"))
    assert_equal users(:member).id, result["owner_id"]
  end

  test "a Link preview of a company does not share its owner" do
    company = companies(:northstar)
    company.update!(owner: users(:member))
    connection = create_cairn_connection!
    link_project!(connection, company)

    post "/api/link/v1/previews", params: JSON.generate({ protocol: "link/v1", refs: [ { type: "company", id: company.id.to_s } ] }),
      headers: bearer(connection)
    assert_response :success
    assert_equal company.name, JSON.parse(response.body).dig("previews", 0, "preview", "title")
    assert_no_match(/#{users(:member).name}|owner/i, response.body)
  end
end
