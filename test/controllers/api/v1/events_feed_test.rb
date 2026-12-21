require "test_helper"

module Api
  module V1
    class EventsFeedTest < ActionDispatch::IntegrationTest
      setup do
        @user = users(:owner)
        @token = ApiToken.generate_for!(user: @user, name: "Events Token", access_level: "read_only")
        @headers = { "Authorization" => "Bearer #{@token.plaintext_token}" }
      end

      test "empty events page echoes given since_id as next_since_id and never returns null" do
        get "/api/v1/events", params: { since_id: 999_999 }, headers: @headers
        assert_response :success
        body = response.parsed_body
        assert_equal [], body["data"]
        assert_equal 999_999, body.dig("pagination", "next_since_id")
        assert_equal false, body.dig("pagination", "has_more")
        assert_equal "1", body["epoch"]
      end

      test "empty events page without since_id returns 0 as next_since_id" do
        DomainEvent.delete_all

        get "/api/v1/events", headers: @headers
        assert_response :success
        body = response.parsed_body
        assert_equal [], body["data"]
        assert_equal 0, body.dig("pagination", "next_since_id")
        assert_equal "1", body["epoch"]
      end

      test "events and /api/v1/me reflect updated events_epoch from WorkspaceSetting" do
        WorkspaceSetting.set("events_epoch", "restored-2026-12-21")

        get "/api/v1/events", headers: @headers
        assert_response :success
        assert_equal "restored-2026-12-21", response.parsed_body["epoch"]

        get "/api/v1/me", headers: @headers
        assert_response :success
        assert_equal "restored-2026-12-21", response.parsed_body.dig("instance", "events_epoch")
      end
    end
  end
end
