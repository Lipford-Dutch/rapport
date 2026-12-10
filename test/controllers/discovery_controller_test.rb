require "test_helper"

class DiscoveryControllerTest < ActionDispatch::IntegrationTest
  test "llms.txt and well-known rapport.json are public and contain zero workspace PII" do
    get llms_txt_path
    assert_response :success
    assert_equal "text/plain; charset=utf-8", response.content_type
    assert_includes response.body, "/mcp"
    assert_includes response.body, "/api/v1"
    assert_not_includes response.body, "owner@example.com"
    assert_not_includes response.body, "Jordan"
    assert_not_includes response.body, "Cedar"

    get well_known_rapport_path
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal "rapport", data["name"]
    assert_equal Rapport::VERSION, data["version"]
    assert_equal "bearer", data.dig("authentication", "type")
    assert_equal "rap_", data.dig("authentication", "prefix")
    assert data.dig("endpoints", "mcp").end_with?("/mcp")
    assert data.dig("endpoints", "openapi").end_with?("/api/v1/openapi.json")
    assert data.dig("endpoints", "skill").end_with?("/api/v1/skill.md")
    assert_not_includes response.body, "owner@example.com"
    assert_not_includes response.body, "Jordan"
  end

  test "returns 404 when RAPPORT_PUBLIC_DISCOVERY is false" do
    prev = ENV["RAPPORT_PUBLIC_DISCOVERY"]
    ENV["RAPPORT_PUBLIC_DISCOVERY"] = "false"

    get llms_txt_path
    assert_response :not_found

    get well_known_rapport_path
    assert_response :not_found
  ensure
    ENV["RAPPORT_PUBLIC_DISCOVERY"] = prev
  end
end
