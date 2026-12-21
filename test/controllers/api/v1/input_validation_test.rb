require "test_helper"

module Api
  module V1
    class InputValidationTest < ActionDispatch::IntegrationTest
      setup do
        @user = users(:owner)
        @token = ApiToken.generate_for!(user: @user, name: "Input Validation Token", access_level: "read_write")
        @headers = {
          "Authorization" => "Bearer #{@token.plaintext_token}",
          "Content-Type" => "application/json"
        }
      end

      test "non-object custom returns 422 over REST" do
        [ [ 1, 2 ], "scalar", 42, true ].each do |bad_custom|
          post "/api/v1/contacts",
            params: JSON.generate({ first_name: "Bad", last_name: "Custom", custom: bad_custom }),
            headers: @headers
          assert_response :unprocessable_content, "Expected 422 for custom=#{bad_custom.inspect}"
          assert_includes response.media_type, "application/problem+json"
          assert_match(/custom must be an object/i, response.parsed_body["detail"])
        end
      end

      test "non-object custom fails only that item inside bulk" do
        post "/api/v1/bulk",
          params: JSON.generate({
            operations: [
              { op: "create", type: "contact", fields: { first_name: "Bad", custom: [ 1, 2 ] } },
              { op: "create", type: "contact", fields: { first_name: "Good", last_name: "Item" } }
            ]
          }),
          headers: @headers
        assert_response :success
        body = response.parsed_body
        assert_equal 2, body["total"]
        assert_equal 1, body["succeeded"]
        assert_equal 1, body["failed"]
        assert_equal false, body["results"][0]["ok"]
        assert_match(/custom must be an object/i, body["results"][0].dig("error", "message"))
        assert_equal true, body["results"][1]["ok"]
      end

      test "non-object custom returns tool error over MCP" do
        post "/mcp",
          params: JSON.generate({
            jsonrpc: "2.0",
            id: 1,
            method: "tools/call",
            params: {
              name: "create_record",
              arguments: {
                type: "contact",
                fields: { first_name: "Bad" },
                custom: [ 1, 2 ]
              }
            }
          }),
          headers: @headers
        assert_response :success
        result = response.parsed_body["result"]
        assert_equal true, result["isError"]
        text = result["content"].map { |c| c["text"] }.join("\n")
        assert_match(/custom must be an object/i, text)
      end

      test "unparseable occurred_at is refused instead of replaced by now" do
        contact = contacts(:jordan)
        post "/api/v1/activities",
          params: JSON.generate({
            subject_type: "Contact",
            subject_id: contact.id,
            kind: "note",
            body: "Test note",
            occurred_at: "garbage"
          }),
          headers: @headers
        assert_response :unprocessable_content
        assert_includes response.media_type, "application/problem+json"
        assert_match(/occurred_at|timestamp|valid/i, response.parsed_body["detail"])
      end

      test "tags object or non-string array is refused while array of strings and comma string work" do
        post "/api/v1/contacts",
          params: JSON.generate({ first_name: "Obj", tags: { a: 1 } }),
          headers: @headers
        assert_response :unprocessable_content
        assert_match(/tags/i, response.parsed_body["detail"])

        post "/api/v1/contacts",
          params: JSON.generate({ first_name: "Mixed", tags: [ "ok", { a: 1 } ] }),
          headers: @headers
        assert_response :unprocessable_content
        assert_match(/tags/i, response.parsed_body["detail"])

        post "/api/v1/contacts",
          params: JSON.generate({ first_name: "Arr", tags: [ "vip", "lead" ] }),
          headers: @headers
        assert_response :created
        assert_equal %w[lead vip], response.parsed_body.dig("data", "tags")

        post "/api/v1/contacts",
          params: JSON.generate({ first_name: "Csv", tags: "alpha, beta" }),
          headers: @headers
        assert_response :created
        assert_equal %w[alpha beta], response.parsed_body.dig("data", "tags")
      end

      test "impossible date 2026-02-31 reports is not a valid date" do
        post "/api/v1/tasks",
          params: JSON.generate({ title: "Follow up", due_on: "2026-02-31" }),
          headers: @headers
        assert_response :unprocessable_content
        assert_includes response.media_type, "application/problem+json"
        assert_match(/is not a valid date/i, response.parsed_body["detail"])
        refute_match(/can't be blank/i, response.parsed_body["detail"])
      end

      test "task due_time and notes round-trip over REST and MCP, and bad due_time returns 422" do
        post "/api/v1/tasks",
          params: JSON.generate({ title: "Timed follow up", due_on: "2026-03-10", due_time: "09:30", notes: "Check pricing" }),
          headers: @headers
        assert_response :created
        data = response.parsed_body["data"]
        assert_equal "09:30", data["due_time"]
        assert_equal "Check pricing", data["notes"]

        patch "/api/v1/tasks/#{data['id']}",
          params: JSON.generate({ due_time: "25:99" }),
          headers: @headers
        assert_response :unprocessable_content
        assert_includes response.media_type, "application/problem+json"
        assert_match(/must be a valid time/i, response.parsed_body["detail"])

        post "/mcp",
          params: JSON.generate({
            jsonrpc: "2.0",
            id: 9,
            method: "tools/call",
            params: {
              name: "create_record",
              arguments: {
                type: "task",
                fields: { title: "MCP timed task", due_on: "2026-03-11", due_time: "15:45", notes: "From MCP" }
              }
            }
          }),
          headers: @headers
        assert_response :success
        result = response.parsed_body["result"]
        assert_not result["isError"]
        created = JSON.parse(result.dig("content", 0, "text"))
        assert_equal "15:45", created["due_time"]
        assert_equal "From MCP", created["notes"]
      end

      test "bulk tag sent as an array adds each tag" do
        contact = contacts(:jordan)
        result = BulkEdit.new(
          record_type: "contacts",
          ids: [ contact.id ],
          action: "add_tag",
          tag: [ "probe", "vip" ],
          by: @user
        ).perform

        assert_equal 1, result.updated.size
        contact.reload
        assert_includes contact.tag_names, "probe"
        assert_includes contact.tag_names, "vip"
        refute contact.tag_names.any? { |t| t.include?("[") }
      end
    end
  end
end
