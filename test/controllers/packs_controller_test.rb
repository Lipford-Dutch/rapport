require "test_helper"

class PacksControllerTest < ActionDispatch::IntegrationTest
  test "owner can view installed and available packs with preview" do
    sign_in_as(users(:owner))
    get packs_path
    assert_response :success
    assert_match "general", response.body
    assert_match "Preview what this pack adds", response.body
  end

  test "member is forbidden from packs admin" do
    sign_in_as(users(:member))
    get packs_path
    assert_response :forbidden

    post install_packs_path, params: { name: "general" }
    assert_response :forbidden
  end

  test "owner can install a pack with sample data" do
    InstalledPack.delete_all
    sign_in_as(users(:owner))

    post install_packs_path, params: { name: "general", sample: "1" }
    assert_redirected_to packs_path
    assert InstalledPack.exists?(name: "general", version: "1.0.0")
    assert Contact.exists?(external_id: "gen-c-1")
  end
end
