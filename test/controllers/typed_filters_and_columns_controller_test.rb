require "test_helper"

class TypedFiltersAndColumnsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "plain-text filter submission works without JavaScript across lists" do
    get deals_path(add_field: "expected_close_on", add_op: "lt", add_value: "2027-01-05")
    assert_response :success
    assert_select ".chip--filter", text: /Expected close is before Jan 5, 2027/

    get deals_path(add_field: "owner", add_op: "eq", add_value: "@me")
    assert_response :success
    assert_select ".chip--filter", text: /Owner is me/

    get contacts_path(add_field: "custom.account_tier", add_op: "eq", add_value: "Preferred")
    assert_response :success
    assert_select ".chip--filter", text: /Account tier is Preferred/
  end

  test "invalid filter values are refused beside the field on lists" do
    [
      [ deals_path, "value", "gt", "abc", /abc is not a number/ ],
      [ deals_path, "expected_close_on", "lt", "soon", /soon is not a date/ ],
      [ deals_path, "status", "eq", "pending", /must be open, won or lost/ ],
      [ deals_path, "stage", "eq", "bogus", /not a stage/ ],
      [ deals_path, "owner", "eq", "Nobody Here", /not a member/ ],
      [ contacts_path, "custom.account_tier", "eq", "Platinum", /not one of the options/ ]
    ].each do |path, field, op, value, pattern|
      get path, params: { add_field: field, add_op: op, add_value: value }
      assert_response :success
      assert_select "details.menu[open] .field--error .hint--error[role=alert]", text: pattern
      assert_select ".chip--filter", count: 0
    end
  end

  test "saved view form refuses invalid filter values beside the row" do
    post saved_views_path, params: {
      saved_view: {
        record_type: "Deal",
        name: "Invalid date",
        filters: [ { field: "expected_close_on", op: "lt", value: "soon" } ]
      }
    }
    assert_response :unprocessable_entity
    assert_select ".filter-row .field--error .hint--error[role=alert]", text: /soon is not a date/
  end

  test "column chooser accepts built-in and custom columns, keeps Name, and carries them into Save view" do
    get contacts_path(cols: %w[email custom.account_tier updated_at])
    assert_response :success
    assert_select "table thead th", text: "Name"
    assert_select "table thead th", text: "Email"
    assert_select "table thead th", text: "Account tier"
    assert_select "table thead th", text: "Updated"
    assert_select "table thead th", text: "Title", count: 0

    get companies_path(cols: %w[name address])
    assert_response :success
    assert_select "table thead th", text: "Name"
    assert_select "table thead th", text: "Address"
    assert_select "table thead th", text: "Website", count: 0

    get new_saved_view_path(record_type: "Contact", cols: %w[name email custom.account_tier])
    assert_response :success
    assert_select "input[name='saved_view[columns][]'][value='email'][checked]"
    assert_select "input[name='saved_view[columns][]'][value='custom.account_tier'][checked]"
    assert_select "input[name='saved_view[columns][]'][value='title'][checked]", count: 0
  end

  test "every pack view in general and auto-dealer renders cleanly on its list page" do
    Rapport::Packs::Installer.install(Rails.root.join("packs/general"), sample: true, owner: users(:owner))
    Rapport::Packs::Installer.install(Rails.root.join("packs/auto-dealer"), sample: true, owner: users(:owner))

    SavedView.where.not(pack_name: nil).find_each do |view|
      path =
        case view.record_type
        when "Contact" then contacts_path(saved_view: view.key)
        when "Company" then companies_path(saved_view: view.key)
        when "Deal" then deals_path(saved_view: view.key)
        end
      get path
      assert_response :success, "Pack view #{view.pack_name}/#{view.key} failed to render"
      assert_select ".list-note", count: 0
    end
  end
end
