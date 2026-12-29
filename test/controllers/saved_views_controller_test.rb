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
    sign_in_as(users(:owner))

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

  test "deleting a view removes it and returns to its list; a pack view says what is lost" do
    sign_in_as(users(:owner))
    view = saved_views(:high_value_deals)

    get edit_saved_view_path(view)
    assert_response :success
    assert_select "form[action=?] button", saved_view_path(view), text: /Delete view/
    lost = "Changes made to it are lost, and in the app, reinstalling the same version of the general pack does not bring it back."
    assert_select ".hint", text: /#{lost}/
    # The sidebar's menu and the Edit page's button.
    asked = css_select("form[action='#{saved_view_path(view)}'][data-turbo-confirm]").map { |form| form["data-turbo-confirm"] }
    assert_equal [ "Delete the view #{view.name} for everyone? No records are deleted. #{lost}" ] * 2, asked

    assert_difference "SavedView.count", -1 do
      delete saved_view_path(view)
    end
    assert_redirected_to deals_path
    follow_redirect!
    assert_match "Deleted the view", response.body
  end

  test "a pack view edited and deleted stays gone after the same version is installed again in the app, but not with --force" do
    sign_in_as(users(:owner))
    post install_packs_path(name: "general")
    view = SavedView.find_by!(record_type: "Contact", key: "my_contacts")
    view.update!(columns: [ "email" ])
    delete saved_view_path(view)

    post install_packs_path(name: "general")
    assert_match "is already installed", flash[:notice]
    assert_not SavedView.exists?(record_type: "Contact", key: "my_contacts")

    assert Rapport::Packs::Installer.install(Rails.root.join("packs/general"), force: true).success?
    restored = SavedView.find_by!(record_type: "Contact", key: "my_contacts")
    assert_not_equal [ "email" ], restored.columns, "as the pack defines it"
  end

  test "duplicating a view opens the copy for editing" do
    sign_in_as(users(:member))
    view = saved_views(:with_email)

    assert_difference "SavedView.count", 1 do
      post duplicate_saved_view_path(view)
    end
    copy = SavedView.order(:id).last
    assert_redirected_to edit_saved_view_path(copy)
    assert_equal "#{view.name} (copy)", copy.name
    assert_equal view.filters, copy.filters
    assert_nil copy.pack_name
  end

  test "a blank new view can switch record type; one saved from a list cannot" do
    sign_in_as(users(:member))

    get new_saved_view_path(record_type: "Deal")
    assert_response :success
    assert_select "nav.segmented a[aria-current=page]", text: "Deals"
    assert_select "nav.segmented a[href=?]", new_saved_view_path(record_type: "Company"), text: "Companies"
    assert_select "select#saved_view_group_by option[value=stage]"
    assert_select "input[type=checkbox][value=last_activity_at]"

    get new_saved_view_path(record_type: "Contact", f: [ "email|is_present" ])
    assert_response :success
    assert_select "nav.segmented", count: 0
  end

  test "a view saves group_by and optional columns, and editing keeps the columns a pack listed" do
    sign_in_as(users(:member))

    post saved_views_path, params: {
      saved_view: { record_type: "Deal", name: "By stage", group_by: "stage", columns: %w[last_activity_at status], filters: [] }
    }
    view = SavedView.find_by!(name: "By stage")
    assert_equal "stage", view.group_by
    assert_equal %w[last_activity_at status], view.columns

    view.update!(columns: %w[name contact status])
    get edit_saved_view_path(view)
    assert_select "input[type=hidden][name=?][value=name]", "saved_view[columns][]"
    assert_select "input[type=checkbox][value=status][checked]"

    post saved_views_path, params: { saved_view: { record_type: "Deal", name: "Bad group", group_by: "value" } }
    assert_response :unprocessable_entity
  end

  test "a grouped deal view shows a header per group with a count and a total, and last activity when asked" do
    sign_in_as(users(:member))
    view = SavedView.create!(shared: true, record_type: "Deal", name: "Grouped", group_by: "stage", columns: %w[last_activity_at])

    get deals_path(saved_view: view.key)
    assert_response :success
    assert_select "tr.table__group th[scope=rowgroup]", text: /Qualified\s+1 deal\s+\$4,200\.00/
    assert_select "th", text: "Last activity"
    assert_select "tbody", minimum: 2
  end

  test "the sidebar groups views by record type with a menu for each, and the list has a Views menu" do
    sign_in_as(users(:member))

    get contacts_path(saved_view: saved_views(:with_email).key)
    assert_response :success
    assert_select "details.sidebar-disclosure[open][data-disclosure-keep-open-value=true]"
    assert_select ".sidebar-disclosure .nav__count", text: SavedView.count.to_s
    assert_select ".sidebar-views__type", text: "Contacts"
    assert_select ".sidebar-views__type", text: "Deals"
    assert_select "a.sidebar-views__add[aria-label=?][href=?]", "New saved view", new_saved_view_path
    assert_select ".sidebar-view details.menu form[action=?]", duplicate_saved_view_path(saved_views(:with_email))
    assert_select ".view-switcher a.view-tabs__saved[aria-current=page]", text: saved_views(:with_email).name
    assert_select ".view-switcher__menu .menu__item", text: /New view/
  end

  test "with more than five views the sidebar section starts folded unless one is open" do
    sign_in_as(users(:member))
    5.times { |n| SavedView.create!(shared: true, record_type: "Company", name: "Extra #{n}") }

    get companies_path
    assert_select "details.sidebar-disclosure:not([open])"

    get companies_path(saved_view: SavedView.find_by!(name: "Extra 3").key)
    assert_select "details.sidebar-disclosure[open]"
  end

  test "only a view's maker or an owner may delete it" do
    sign_in_as(users(:member))
    pack_view = saved_views(:high_value_deals)
    get edit_saved_view_path(pack_view)
    assert_response :forbidden
    assert_no_difference("SavedView.count") { delete saved_view_path(pack_view) }
    assert_response :forbidden

    post saved_views_path, params: { saved_view: { record_type: "Contact", name: "Mine", filters: [] } }
    mine = SavedView.find_by!(name: "Mine")
    assert_equal users(:member), mine.created_by
    post duplicate_saved_view_path(pack_view)
    assert_equal users(:member), SavedView.order(:id).last.created_by
    assert_difference("SavedView.count", -1) { delete saved_view_path(mine) }

    others = SavedView.create!(record_type: "Contact", name: "Owner's", created_by: users(:owner))
    assert_no_difference("SavedView.count") { delete saved_view_path(others) }
  end

  test "only the creator can see or change a private view, even with a known key or id" do
    sign_in_as(users(:member))
    post saved_views_path, params: { saved_view: { name: "Private prospects", record_type: "Company", sort_field: "name", sort_direction: "desc" } }
    view = SavedView.find_by!(name: "Private prospects")
    assert_not view.shared?
    follow_redirect!
    assert_select ".view-switcher__menu", text: /My views/
    assert_select "th[aria-sort=descending]", text: /Name/

    sign_in_as(users(:owner))
    get companies_path(saved_view: view.key)
    assert_select ".view-switcher__menu", count: 0
    assert_no_match view.name, response.body
    get edit_saved_view_path(view)
    assert_response :not_found
    post duplicate_saved_view_path(view)
    assert_response :not_found
    patch saved_view_path(view), params: { saved_view: { name: "Stolen", shared: "1" } }
    assert_response :not_found
    delete saved_view_path(view)
    assert_response :not_found
    assert_not view.reload.shared?

    sign_in_as(users(:member))
    patch saved_view_path(view), params: { saved_view: { name: view.name, shared: "1" } }
    assert view.reload.shared?
    sign_in_as(users(:owner))
    get companies_path
    assert_select ".view-switcher__menu", text: /Team views.*Private prospects/m
    delete saved_view_path(view)
    assert_not SavedView.exists?(view.id)
  end

  test "members can publish directly but cannot rename another member's team view" do
    sign_in_as(users(:owner))
    post saved_views_path, params: { saved_view: { record_type: "Contact", name: "Published", shared: "1" } }
    view = SavedView.find_by!(name: "Published")
    sign_in_as(users(:member))
    get contacts_path(saved_view: view.key)
    assert_select ".view-tabs__saved", text: "Published"
    patch saved_view_path(view), params: { saved_view: { name: "Renamed" } }
    assert_response :forbidden
    assert_equal "Published", view.reload.name
  end
end
