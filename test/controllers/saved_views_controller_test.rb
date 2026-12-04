require "test_helper"

class SavedViewsControllerTest < ActionDispatch::IntegrationTest
  test "member can create and edit a saved view and edit a pack view" do
    sign_in_as(users(:member))

    get new_saved_view_path(record_type: "Contact", f: [ "email|is_present" ], sort: "name", dir: "asc")
    assert_response :success

    assert_difference "SavedView.count", 1 do
      post saved_views_path, params: {
        saved_view: {
          record_type: "Contact",
          name: "Has email",
          filters: [ { field: "email", op: "is_present", value: "" } ],
          sort_field: "name",
          sort_direction: "asc"
        }
      }
    end
    created = SavedView.find_by!(record_type: "Contact", name: "Has email")
    assert_redirected_to contacts_path(saved_view: created.key)

    # Edit a pack view
    pack_view = saved_views(:with_email)
    get edit_saved_view_path(pack_view)
    assert_response :success
    assert_match "Shipped by the general pack", response.body

    patch saved_view_path(pack_view), params: {
      saved_view: {
        name: "Reachable contacts",
        filters: [ { field: "email", op: "is_present", value: "" } ],
        sort_field: "name",
        sort_direction: "asc"
      }
    }
    assert_redirected_to contacts_path(saved_view: pack_view.key)
    assert_equal "Reachable contacts", pack_view.reload.name
    assert_equal 2, pack_view.version
  end

  test "list pages apply saved views and URL filters" do
    sign_in_as(users(:member))

    get contacts_path(saved_view: saved_views(:with_email).key)
    assert_response :success
    assert_match "From general pack", response.body
    assert_match "Email is present", response.body

    get deals_path(saved_view: saved_views(:high_value_deals).key)
    assert_response :success
    assert_match "Value is greater than 4000", response.body
    assert_match deals(:renewal).name, response.body
  end
end
