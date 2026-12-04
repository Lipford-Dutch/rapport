require "test_helper"

class SavedViewsControllerTest < ActionDispatch::IntegrationTest
  test "member can create and update a view with three filters (core, custom, tag) and read them back" do
    sign_in_as(users(:member))

    get new_saved_view_path(record_type: "Contact", f: [ "email|is_present", "custom.account_tier|eq|Preferred" ], sort: "name", dir: "asc")
    assert_response :success

    three_filters = [
      { field: "email", op: "is_present", value: "" },
      { field: "custom.account_tier", op: "eq", value: "Preferred" },
      { field: "tag", op: "eq", value: "vip" },
      { field: "", op: "eq", value: "" }
    ]

    assert_difference "SavedView.count", 1 do
      post saved_views_path, params: {
        saved_view: {
          record_type: "Contact",
          name: "Preferred VIPs",
          filters: three_filters,
          sort_field: "name",
          sort_direction: "asc"
        }
      }
    end

    created = SavedView.find_by!(record_type: "Contact", name: "Preferred VIPs")
    assert_redirected_to contacts_path(saved_view: created.key)
    assert_equal [
      { "field" => "email", "op" => "is_present" },
      { "field" => "custom.account_tier", "op" => "eq", "value" => "Preferred" },
      { "field" => "tag", "op" => "eq", "value" => "vip" }
    ], created.filters

    # Read back on the contacts list
    get contacts_path(saved_view: created.key)
    assert_response :success
    assert_match "Email is present", response.body
    assert_match "Account tier is Preferred", response.body
    assert_match "Tag is vip", response.body

    # Update all three filters
    updated_filters = [
      { field: "phone", op: "is_present", value: "" },
      { field: "custom.account_tier", op: "not_eq", value: "Standard" },
      { field: "tag", op: "contains", value: "vi" }
    ]
    patch saved_view_path(created), params: {
      saved_view: {
        name: "Reachable VIPs",
        filters: updated_filters,
        sort_field: "updated_at",
        sort_direction: "desc"
      }
    }
    assert_redirected_to contacts_path(saved_view: created.key)
    created.reload
    assert_equal 2, created.version
    assert_equal 3, created.filters.size
    assert_equal "phone", created.filters[0]["field"]
    assert_equal "custom.account_tier", created.filters[1]["field"]
    assert_equal "tag", created.filters[2]["field"]
  end

  test "editing a two-filter pack view and changing only its name keeps both filters" do
    sign_in_as(users(:member))

    pack_view = saved_views(:high_value_deals)
    assert_equal 2, pack_view.filters.size

    get edit_saved_view_path(pack_view)
    assert_response :success
    assert_match "Shipped by the general pack", response.body

    patch saved_view_path(pack_view), params: {
      saved_view: {
        name: "Big open deals",
        filters: pack_view.filters + [ { field: "", op: "eq", value: "" } ],
        sort_field: pack_view.sort_field,
        sort_direction: pack_view.sort_direction
      }
    }
    assert_redirected_to deals_path(saved_view: pack_view.key)
    pack_view.reload
    assert_equal "Big open deals", pack_view.name
    assert_equal 2, pack_view.version
    assert_equal [
      { "field" => "status", "op" => "eq", "value" => "open" },
      { "field" => "value", "op" => "gt", "value" => "4000" }
    ], pack_view.filters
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
