require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

# The CLI, the REST API and the MCP server render a template to the same text
# and report the same unfilled variables.
class TemplateRenderSurfacesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:owner)
    @token = ApiToken.generate_for!(user: @user, name: "Render", access_level: "read_only")
    @deal = deals(:renewal)
    Rapport::Templates::Business.update(name: "Northside", phone: "")
    @template = MessageTemplate.create!(key: "surfaces", name: "Surfaces", kind: "email",
      subject: "{{deal.custom.deal_priority}} for {{business.name}}",
      body: "Hi {{contact.first_name}}, {{user.first_name}} here. Call {{business.phone}} at [a good time]. {{store}}")
  end

  EXPECTED_BODY = "Hi Jordan, Alex here. Call  at [a good time]. {{store}}".freeze
  EXPECTED_UNFILLED = [
    { "variable" => "a good time", "reason" => "fill_in" },
    { "variable" => "business.phone", "reason" => "empty" },
    { "variable" => "store", "reason" => "unknown" }
  ].freeze

  def assert_rendered(data, surface)
    assert_equal "High for Northside", data["subject"], surface
    assert_equal EXPECTED_BODY, data["body"], surface
    assert_equal EXPECTED_UNFILLED, data["unfilled"], surface
  end

  test "REST, MCP and the CLI return the same text and unfilled list" do
    post "/api/v1/templates/#{@template.key}/render",
      params: JSON.generate({ subject_type: "deal", subject_id: @deal.id }),
      headers: { "Authorization" => "Bearer #{@token.plaintext_token}", "Content-Type" => "application/json" }
    assert_response :success
    assert_rendered response.parsed_body["data"], "REST"

    post "/mcp", params: JSON.generate({ jsonrpc: "2.0", id: 1, method: "tools/call",
      params: { name: "render_template", arguments: { template: @template.key, subject_type: "deal", subject_id: @deal.id } } }),
      headers: { "Authorization" => "Bearer #{@token.plaintext_token}", "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }
    assert_rendered JSON.parse(response.parsed_body.dig("result", "content", 0, "text")), "MCP"

    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new).run(
      %W[templates render #{@template.key} --subject-type deal --subject-id #{@deal.id} --as #{@user.email_address} --json])
    assert_equal Rapport::CLI::OK, code, err.string
    assert_rendered JSON.parse(out.string), "CLI"
  end

  test "the served OpenAPI documents the unfilled list on render" do
    get "/api/v1/openapi.json", headers: { "Authorization" => "Bearer #{@token.plaintext_token}" }
    doc = response.parsed_body
    ref = doc.dig("paths", "/api/v1/templates/{id}/render", "post", "responses", "200", "content", "application/json", "schema", "$ref")
    assert_equal "#/components/schemas/TemplateRenderResponse", ref
    unfilled = doc.dig("components", "schemas", "TemplateRenderResponse", "properties", "data", "properties", "unfilled")
    assert_equal %w[empty unknown fill_in], unfilled.dig("items", "properties", "reason", "enum")
  end
end
