require "test_helper"
require Rails.root.join("db/migrate/20261229210000_add_secret_digest_to_sessions")

# Run on this worker's database inside the test's transaction, which rolls it back.
class SessionSecretMigrationTest < ActionDispatch::IntegrationTest
  teardown { Session.reset_column_information }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { AddSecretDigestToSessions.new.migrate(direction) }
    Session.reset_column_information
  end

  def counter
    Session.connection.select_value("SELECT seq FROM sqlite_sequence WHERE name = 'sessions'")
  end

  test "sessions end, their id counter stays, and API, MCP and inbound webhook tokens keep working" do
    token = ApiToken.generate_for!(user: users(:owner), name: "Script")
    hook = InboundWebhook.create!(name: "Site form")
    headers = { "Authorization" => "Bearer #{token.plaintext_token}" }
    migrate(:down)
    now = Time.current.to_fs(:db)
    2.times { Session.connection.execute("INSERT INTO sessions (user_id, created_at, updated_at) VALUES (#{users(:owner).id}, '#{now}', '#{now}')") }
    tokens = [ ApiToken, InboundWebhook ].map { |model| model.order(:id).map(&:attributes) }
    ids = counter

    migrate(:up)

    assert_equal 0, Session.count
    assert_equal ids, counter
    assert_equal tokens, [ ApiToken, InboundWebhook ].map { |model| model.order(:id).map(&:attributes) }
    get "/api/v1/contacts", headers: headers
    assert_response :success
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json,
      headers: headers.merge("Content-Type" => "application/json", "Accept" => "application/json, text/event-stream")
    assert_response :success
    assert_difference -> { Contact.count } do
      post "/hooks/in/#{hook.revealed_token || hook.token}", params: { first_name: "Avery", email: "avery@example.test" }, as: :json
    end
  end
end
