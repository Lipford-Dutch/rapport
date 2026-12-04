require "test_helper"

class MessageTemplatesControllerTest < ActionDispatch::IntegrationTest
  test "member can view read-only templates with copy button" do
    sign_in_as(users(:member))
    get templates_path
    assert_response :success
    assert_match "Introduction email", response.body
    assert_match "Follow-up check-in", response.body
    assert_match "From general pack", response.body
    assert_match "Copy", response.body
  end
end
