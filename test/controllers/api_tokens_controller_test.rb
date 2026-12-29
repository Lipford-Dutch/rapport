require "test_helper"

class ApiTokensControllerTest < ActionDispatch::IntegrationTest
  test "member can create, see snippets once, and revoke own tokens but not another member's token" do
    owner_token = ApiToken.generate_for!(user: users(:owner), name: "Owner Key")

    sign_in_as users(:member)
    get api_tokens_path
    assert_response :success
    assert_includes response.body, "API &amp; Agents"
    assert_includes response.body, "claude mcp add --transport http"
    assert_not_includes response.body, "Owner Key"

    assert_difference("ApiToken.count", 1) do
      post api_tokens_path, params: {
        api_token: { name: "My Claude Code", agent_label: "Claude Code", access_level: "read_write" },
        expires_in: "30d"
      }
    end
    assert_response :created
    created = users(:member).api_tokens.ordered.first
    assert_includes response.body, created.prefix
    assert_includes response.body, "Copy this token now"

    # Reloading index never shows the raw token again.
    get api_tokens_path
    assert_response :success
    assert_not_includes response.body, "Copy this token now"

    # Member cannot revoke owner's token.
    patch revoke_api_token_path(owner_token)
    assert_response :not_found
    assert_not owner_token.reload.revoked?

    # Member can revoke their own token.
    patch revoke_api_token_path(created)
    assert_redirected_to api_tokens_path
    assert created.reload.revoked?
  end

  test "owner can view and revoke any member's token" do
    member_token = ApiToken.generate_for!(user: users(:member), name: "Member Key")

    sign_in_as users(:owner)
    get api_tokens_path
    assert_response :success
    assert_includes response.body, "Team tokens"
    assert_includes response.body, "Member Key"
    assert_select "form[data-turbo-confirm*='Any agent using it will lose access immediately. This cannot be undone.']"

    patch revoke_api_token_path(member_token)
    assert_redirected_to api_tokens_path
    assert member_token.reload.revoked?
  end
end
