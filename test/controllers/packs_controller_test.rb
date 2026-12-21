require "test_helper"

class PacksControllerTest < ActionDispatch::IntegrationTest
  test "owner can view installed and available packs with preview" do
    sign_in_as(users(:owner))
    get packs_path
    assert_response :success
    assert_match "general", response.body
    assert_match "Preview what this pack adds", response.body
  end

  test "each pack is listed once, installed first, with Reinstall / update on its own card" do
    sign_in_as(users(:owner))
    get packs_path
    assert_response :success
    assert_select "article.pack#pack_general", count: 1
    assert_select "article.pack:first-child#pack_general" do
      assert_select ".chip", /Installed|Update available/
      assert_select ".meta", /Installed v#{InstalledPack.find_by!(name: "general").version} on/
      assert_select "input[type=submit][value='Reinstall / update']"
    end
    assert_select "article.pack#pack_auto-dealer input[type=submit][value='Install pack']"
    assert_select "article.pack input[type=submit][value='Reinstall / update']", count: 1
    assert_match "never changes the fields, stages or names you edited in the app", response.body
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
    assert InstalledPack.exists?(name: "general", version: "1.5.0")
    assert Contact.exists?(external_id: "gen-c-1")
  end

  test "the packs page offers to make a pack's pipeline the main one, and the Pipelines page lists them with archive buttons" do
    sign_in_as(users(:owner))
    get packs_path
    assert_select "input#primary_auto-dealer[checked]"
    get pipelines_path
    assert_select "#pipeline_1 .chip", text: "Main"
    assert_select "#pipeline_2 button", text: "Archive"

    post install_packs_path, params: { name: "auto-dealer", primary: "0" }
    assert_equal "default", Pipeline.current.key
    post install_packs_path, params: { name: "auto-dealer", primary: "1" }
    assert_equal "road_to_the_sale", Pipeline.current.key
  end
end
