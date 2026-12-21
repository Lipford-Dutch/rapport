require "test_helper"

module Api
  module V1
    class IdempotencyConcurrencyTest < ActionDispatch::IntegrationTest
      self.use_transactional_tests = false

      setup do
        @user = users(:owner)
        @token = ApiToken.generate_for!(user: @user, name: "Concurrency Token", access_level: "read_write")
        @created_contact_ids = []
      end

      teardown do
        Contact.where(id: @created_contact_ids).destroy_all if @created_contact_ids.any?
        @token&.destroy
        ActiveRecord::Base.connection.execute("DELETE FROM search_entries")
      end

      test "parallel requests with the same Idempotency-Key create only one record and never 500" do
        key = "parallel-key-#{SecureRandom.hex(6)}"
        payload = JSON.generate({ first_name: "Ada", last_name: "Parallel", email: "ada-parallel-#{SecureRandom.hex(4)}@example.com" })
        barrier = Queue.new
        ready = Queue.new

        threads = 4.times.map do
          Thread.new do
            Rails.application.executor.wrap do
              ready << true
              barrier.pop
              env = Rack::MockRequest.env_for(
                "/api/v1/contacts",
                method: "POST",
                input: payload,
                "CONTENT_TYPE" => "application/json",
                "HTTP_AUTHORIZATION" => "Bearer #{@token.plaintext_token}",
                "HTTP_IDEMPOTENCY_KEY" => key
              )
              status, headers, body = Rails.application.call(env)
              raw = +""
              body.each { |chunk| raw << chunk.to_s }
              body.close if body.respond_to?(:close)
              { status: status, content_type: headers["content-type"].to_s, replayed: headers["idempotency-replayed"], body: raw }
            end
          end
        end

        4.times { ready.pop }
        4.times { barrier << true }
        results = threads.map(&:value)

        statuses = results.map { |r| r[:status] }
        assert statuses.all? { |s| [ 201, 409 ].include?(s) },
          "Expected only 201 or 409 responses under concurrency, got: #{statuses.inspect} (#{results.map { |r| r[:body][0, 120] }.inspect})"

        created_ids = results
          .select { |r| r[:status] == 201 }
          .map { |r| JSON.parse(r[:body]).dig("data", "id") }
          .uniq
        @created_contact_ids.concat(created_ids)

        assert_equal 1, created_ids.size, "Expected exactly 1 contact created across 4 parallel requests, got #{created_ids.inspect}"

        # Every 409 must be application/problem+json mentioning in progress.
        results.select { |r| r[:status] == 409 }.each do |r|
          assert_includes r[:content_type], "application/problem+json"
          parsed = JSON.parse(r[:body])
          assert_equal 409, parsed["status"]
          assert_match(/in progress/i, parsed["detail"])
        end

        # After completion, a subsequent request replays the original 201 response.
        post "/api/v1/contacts",
          params: payload,
          headers: {
            "Authorization" => "Bearer #{@token.plaintext_token}",
            "Content-Type" => "application/json",
            "Idempotency-Key" => key
          }
        assert_response :created
        assert_equal "true", response.headers["Idempotency-Replayed"]
        assert_equal created_ids.first, response.parsed_body.dig("data", "id")
      end

      test "second request while first is in progress gets 409 problem+json" do
        key = "in-progress-key-#{SecureRandom.hex(6)}"
        payload = JSON.generate({ first_name: "Grace", last_name: "Hopper", email: "grace-#{SecureRandom.hex(4)}@example.com" })

        entered = Queue.new
        release = Queue.new
        original_create = Rapport::Records.method(:create)

        Rapport::Records.singleton_class.define_method(:create) do |*args, **kwargs|
          entered << true
          release.pop
          original_create.call(*args, **kwargs)
        end

        first_thread = Thread.new do
          Rails.application.executor.wrap do
            env = Rack::MockRequest.env_for(
              "/api/v1/contacts",
              method: "POST",
              input: payload,
              "CONTENT_TYPE" => "application/json",
              "HTTP_AUTHORIZATION" => "Bearer #{@token.plaintext_token}",
              "HTTP_IDEMPOTENCY_KEY" => key
            )
            status, headers, body = Rails.application.call(env)
            raw = +""
            body.each { |chunk| raw << chunk.to_s }
            body.close if body.respond_to?(:close)
            { status: status, headers: headers, body: raw }
          end
        end

        entered.pop

        # While the first request is blocked inside create, send a second with the same key and body.
        post "/api/v1/contacts",
          params: payload,
          headers: {
            "Authorization" => "Bearer #{@token.plaintext_token}",
            "Content-Type" => "application/json",
            "Idempotency-Key" => key
          }
        assert_response :conflict
        assert_includes response.media_type, "application/problem+json"
        assert_match(/in progress/i, response.parsed_body["detail"])

        release << true
        first = first_thread.value
        assert_equal 201, first[:status]
        created_id = JSON.parse(first[:body]).dig("data", "id")
        @created_contact_ids << created_id

        # Once finished, replaying returns the stored 201 response.
        post "/api/v1/contacts",
          params: payload,
          headers: {
            "Authorization" => "Bearer #{@token.plaintext_token}",
            "Content-Type" => "application/json",
            "Idempotency-Key" => key
          }
        assert_response :created
        assert_equal "true", response.headers["Idempotency-Replayed"]
        assert_equal created_id, response.parsed_body.dig("data", "id")
      ensure
        release << true rescue nil
        Rapport::Records.singleton_class.define_method(:create, original_create) if original_create
      end
    end
  end
end
