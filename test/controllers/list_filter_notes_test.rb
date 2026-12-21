require "test_helper"

# A filter whose value makes no sense says so on the list page, whether it
# came from the URL, the Filter menu or a saved view.
class ListFilterNotesTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "a number filter with text says which filter matches nothing" do
    get deals_path(f: [ "value|gt|abc" ])
    assert_response :success
    assert_select ".list-note[role=status]", text: /Value is greater than abc: abc is not a number, so this filter matches nothing/
    assert_select "table tbody tr", count: 0
  end

  test "a filter added from the menu with a value that is no date is refused beside the field" do
    get contacts_path(add_field: "created_at", add_op: "lt", add_value: "yesterday")
    assert_response :success
    assert_select "details.menu[open] .field--error .hint--error[role=alert]", text: /yesterday is not a date/
    assert_select ".chip--filter", count: 0
  end

  test "a saved view that already carries a bad value says so" do
    view = SavedView.create!(shared: true, record_type: "Deal", name: "Odd")
    view.update_column(:filters, [ { "field" => "expected_close_on", "op" => "gt", "value" => "soon" } ])
    get deals_path(saved_view: view.key)
    assert_response :success
    assert_select ".list-note", text: /Expected close is greater than soon: soon is not a date/
  end

  test "a sensible filter carries no note" do
    get deals_path(f: [ "value|gt|1000" ])
    assert_response :success
    assert_select ".list-note", count: 0
  end
end
