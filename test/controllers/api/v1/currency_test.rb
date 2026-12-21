require "test_helper"

# The workspace currency is named once in /me and the schema; amounts stay numbers.
class ApiV1CurrencyTest < ActionDispatch::IntegrationTest
  setup do
    @token = ApiToken.generate_for!(user: users(:owner), name: "Currency", access_level: "read_only")
    Rapport::Money.code = "EUR"
  end

  def headers = { "Authorization" => "Bearer #{@token.plaintext_token}", "Accept" => "application/json" }

  test "me and schema name the workspace currency while deal values stay plain numbers" do
    get "/api/v1/me", headers: headers
    assert_equal "EUR", JSON.parse(response.body).dig("instance", "currency")

    get "/api/v1/schema", headers: headers
    assert_equal "EUR", JSON.parse(response.body)["currency"]

    get "/api/v1/deals/#{deals(:renewal).id}", headers: headers
    assert_equal 4200.0, JSON.parse(response.body).dig("data", "value").to_f
    assert_no_match "€", response.body
  end

  test "the MCP schema names it too" do
    tools = Rapport::Mcp::Server.build(actor: users(:owner)).tools
    schema = JSON.parse(tools["describe_schema"].call.content.first[:text])
    assert_equal "EUR", schema["currency"]
  end

  test "the served OpenAPI document describes the currency on me and schema" do
    get "/api/v1/openapi.json", headers: headers
    doc = JSON.parse(response.body)
    me = doc.dig("components", "schemas", "MeResponse") ||
      doc.dig("paths", "/api/v1/me", "get", "responses", "200", "content", "application/json", "schema")
    me = doc.dig(*me["$ref"].delete_prefix("#/").split("/")) if me["$ref"]
    assert_equal Rapport::Money.codes, me.dig("properties", "instance", "properties", "currency", "enum")
    assert_includes me.dig("properties", "instance", "required"), "currency"
    schema = doc.dig("components", "schemas", "SchemaResponse")
    assert_includes schema["required"], "currency"
  end
end
