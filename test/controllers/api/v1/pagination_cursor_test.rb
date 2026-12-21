require "test_helper"

module Api
  module V1
    class PaginationCursorTest < ActionDispatch::IntegrationTest
      setup do
        @user = users(:owner)
        @token = ApiToken.generate_for!(user: @user, name: "Pagination Token", access_level: "read_write")
        @headers = { "Authorization" => "Bearer #{@token.plaintext_token}" }
      end

      test "archiving a record from page 1 does not skip any record on page 2" do
        created = 5.times.map do |i|
          Contact.create!(first_name: "Page#{i}", last_name: "Test", email: "page#{i}-#{SecureRandom.hex(4)}@example.com")
        end

        get "/api/v1/contacts", params: { limit: 2 }, headers: @headers
        assert_response :success
        page1 = response.parsed_body
        assert_equal true, page1.dig("pagination", "has_more")
        page1_ids = page1["data"].map { |r| r["id"] }
        cursor = page1.dig("pagination", "next_cursor")
        assert cursor.present?

        # Archive the first record on page 1 before requesting page 2.
        Contact.find(page1_ids.first).archive!

        seen = page1_ids.dup
        while cursor
          get "/api/v1/contacts", params: { limit: 2, cursor: cursor }, headers: @headers
          assert_response :success
          body = response.parsed_body
          ids = body["data"].map { |r| r["id"] }
          assert_empty(seen & ids, "Duplicate record returned across pages: #{(seen & ids).inspect}")
          seen.concat(ids)
          cursor = body.dig("pagination", "next_cursor")
        end

        created.each do |c|
          assert_includes seen, c.id, "Expected contact #{c.id} not to be skipped after mid-sync archive"
        end
      end

      test "legacy offset cursor is still accepted for one release" do
        5.times do |i|
          Contact.create!(first_name: "Legacy#{i}", last_name: "Cursor", email: "legacy#{i}-#{SecureRandom.hex(4)}@example.com")
        end

        all_ids = Contact.active.order(:id).pluck(:id)
        legacy_cursor = Base64.urlsafe_encode64(JSON.generate({ offset: 2 }), padding: false)

        get "/api/v1/contacts", params: { limit: 2, cursor: legacy_cursor }, headers: @headers
        assert_response :success
        returned_ids = response.parsed_body["data"].map { |r| r["id"] }
        assert_equal all_ids[2, 2], returned_ids
      end

      test "saved-view sort pages by sort value plus id without skipping when page 1 shrinks" do
        pipeline = pipelines(:default)
        stage = pipeline.stages.first
        contact = contacts(:jordan)
        deals = [
          Deal.create!(name: "Alpha Deal", value: 500, owner: @user, pipeline: pipeline, stage: stage, contact: contact, expected_close_on: Date.new(2026, 6, 1)),
          Deal.create!(name: "Beta Deal", value: 500, owner: @user, pipeline: pipeline, stage: stage, contact: contact, expected_close_on: nil),
          Deal.create!(name: "Gamma Deal", value: 300, owner: @user, pipeline: pipeline, stage: stage, contact: contact, expected_close_on: Date.new(2026, 5, 1)),
          Deal.create!(name: "Delta Deal", value: 100, owner: @user, pipeline: pipeline, stage: stage, contact: contact, expected_close_on: nil)
        ]

        view = SavedView.create!(
          record_type: "Deal",
          key: "test_value_desc",
          name: "Value Desc",
          sort: { "field" => "value", "direction" => "desc" },
          shared: true,
          created_by: @user
        )

        get "/api/v1/deals", params: { limit: 2, view: view.key }, headers: @headers
        assert_response :success
        page1 = response.parsed_body
        page1_ids = page1["data"].map { |r| r["id"] }
        cursor = page1.dig("pagination", "next_cursor")
        assert cursor.present?

        # Archive the first deal on page 1 mid-sync.
        Deal.find(page1_ids.first).archive!

        seen = page1_ids.dup
        while cursor
          get "/api/v1/deals", params: { limit: 2, view: view.key, cursor: cursor }, headers: @headers
          assert_response :success
          body = response.parsed_body
          ids = body["data"].map { |r| r["id"] }
          assert_empty(seen & ids, "Duplicate deal returned across saved-view pages")
          seen.concat(ids)
          cursor = body.dig("pagination", "next_cursor")
        end

        deals.each do |d|
          assert_includes seen, d.id, "Expected deal #{d.id} not to be skipped in saved-view pagination"
        end
      end

      test "company timeline uses keyset cursor and does not skip when page 1 entry is deleted" do
        company = companies(:northstar)
        now = Time.current.change(usec: 0)
        entries = 5.times.map do |i|
          company.activities.create!(kind: "note", body: "Timeline #{i}", user: @user, occurred_at: now - i.minutes)
        end

        get "/api/v1/companies/#{company.id}/timeline", params: { limit: 2 }, headers: @headers
        assert_response :success
        page1 = response.parsed_body
        page1_ids = page1["data"].map { |r| r["id"] }
        cursor = page1.dig("pagination", "next_cursor")
        assert cursor.present?

        Activity.find(page1_ids.first).destroy!

        seen = page1_ids.dup
        while cursor
          get "/api/v1/companies/#{company.id}/timeline", params: { limit: 2, cursor: cursor }, headers: @headers
          assert_response :success
          body = response.parsed_body
          ids = body["data"].map { |r| r["id"] }
          assert_empty(seen & ids, "Duplicate timeline entry across pages")
          seen.concat(ids)
          cursor = body.dig("pagination", "next_cursor")
        end

        entries.each do |e|
          assert_includes seen, e.id, "Expected activity #{e.id} not to be skipped on company timeline"
        end
      end

      test "malformed cursor returns 422 problem+json" do
        get "/api/v1/contacts", params: { cursor: "not-valid-base64!!!" }, headers: @headers
        assert_response :unprocessable_content
        assert_includes response.media_type, "application/problem+json"
        assert_match(/cursor/i, response.parsed_body["detail"])
      end
    end
  end
end
