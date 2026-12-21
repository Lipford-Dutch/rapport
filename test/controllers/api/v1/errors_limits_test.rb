require "test_helper"

module Api
  module V1
    class ErrorsLimitsTest < ActionDispatch::IntegrationTest
      setup do
        @user = users(:owner)
        @other_user = users(:member)
        @token = ApiToken.generate_for!(user: @user, name: "Limits Token A", access_level: "read_write")
        @token_b = ApiToken.generate_for!(user: @user, name: "Limits Token B", access_level: "read_write")
        @other_token = ApiToken.generate_for!(user: @other_user, name: "Other Member Token", access_level: "read_write")
      end

      test "unknown /api/v1 paths and methods return 404 application/problem+json" do
        get "/api/v1/does-not-exist", headers: { "Authorization" => "Bearer #{@token.plaintext_token}" }
        assert_response :not_found
        assert_includes response.media_type, "application/problem+json"
        assert_equal 404, response.parsed_body["status"]

        get "/api/v1/does-not-exist"
        assert_response :not_found
        assert_includes response.media_type, "application/problem+json"

        delete "/api/v1/contacts", headers: { "Authorization" => "Bearer #{@token.plaintext_token}" }
        assert_response :not_found
        assert_includes response.media_type, "application/problem+json"
      end

      test "unparseable JSON returns 400 application/problem+json" do
        post "/api/v1/contacts",
          params: "{not valid json",
          headers: {
            "Authorization" => "Bearer #{@token.plaintext_token}",
            "Content-Type" => "application/json"
          }
        assert_response :bad_request
        assert_includes response.media_type, "application/problem+json"
        assert_equal 400, response.parsed_body["status"]
      end

      test "/api/v1 refuses body over 1 MiB on Content-Length with 413 problem+json" do
        post "/api/v1/contacts",
          params: "{",
          headers: {
            "Authorization" => "Bearer #{@token.plaintext_token}",
            "Content-Type" => "application/json",
            "Content-Length" => (Rapport::Api::MAX_BODY_BYTES + 1).to_s
          }
        assert_response :content_too_large
        assert_includes response.media_type, "application/problem+json"
        assert_equal 413, response.parsed_body["status"]
      end

      test "/mcp refuses body over 1 MiB on Content-Length with 413 JSON-RPC error" do
        post "/mcp",
          params: "{",
          headers: {
            "Authorization" => "Bearer #{@token.plaintext_token}",
            "Content-Type" => "application/json",
            "Content-Length" => (Rapport::Api::MAX_BODY_BYTES + 1).to_s
          }
        assert_response :content_too_large
        assert_includes response.media_type, "application/json"
        assert_equal "2.0", response.parsed_body["jsonrpc"]
        assert_match(/too large|limit/i, response.parsed_body.dig("error", "message"))
      end

      test "file uploads keep their own size limit above the 1 MiB JSON cap" do
        contact = contacts(:jordan)
        payload = "x" * (Rapport::Api::MAX_BODY_BYTES + 1024)
        file = Rack::Test::UploadedFile.new(StringIO.new(payload), "text/plain", false, original_filename: "large.txt")

        post "/api/v1/contacts/#{contact.id}/files",
          params: { file: file },
          headers: { "Authorization" => "Bearer #{@token.plaintext_token}" }
        assert_response :created
        assert_equal "large.txt", response.parsed_body.dig("data", 0, "filename")
      end

      test "rate limits count per member across multiple tokens" do
        original_limit = Rapport::Settings.method(:api_rate_limit)
        memory_store = ActiveSupport::Cache::MemoryStore.new
        original_cache = Api::V1::MetaController.cache_store

        Rapport::Settings.singleton_class.define_method(:api_rate_limit) { |_env = ENV| 2 }
        Api::V1::BaseController.cache_store = memory_store
        Api::V1::MetaController.cache_store = memory_store

        2.times do
          get "/api/v1/me", headers: { "Authorization" => "Bearer #{@token.plaintext_token}" }
          assert_response :success
        end

        # Second token belonging to the SAME member must be rate-limited.
        get "/api/v1/me", headers: { "Authorization" => "Bearer #{@token_b.plaintext_token}" }
        assert_response :too_many_requests
        assert_includes response.media_type, "application/problem+json"

        # A token belonging to a DIFFERENT member still succeeds.
        get "/api/v1/me", headers: { "Authorization" => "Bearer #{@other_token.plaintext_token}" }
        assert_response :success
      ensure
        Rapport::Settings.singleton_class.define_method(:api_rate_limit, original_limit) if original_limit
        Api::V1::BaseController.cache_store = original_cache
        Api::V1::MetaController.cache_store = original_cache
      end
    end
  end
end
