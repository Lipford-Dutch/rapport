require "test_helper"

# List and table cells: an empty value is a blank cell, a long one carries
# its full text in a title, and Updated is no longer a default column.
class ListCellsTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "an empty cell on the contacts, companies and deals lists is blank" do
    Contact.create!(first_name: "Bare")
    Company.create!(name: "Bare Co")
    deal = Deal.create!(name: "Bare deal", pipeline: pipelines(:default), stage: stages(:lead), owner: users(:owner), contact: contacts(:maya))
    deal.update_columns(contact_id: nil)

    get contacts_path
    row = css_select("tr.table__row--clickable").find { |tr| tr.text.include?("Bare") }
    %w[Company Title Email Phone Tags].each { |label| assert_equal "", row.at_css("td[data-label='#{label}']").text.strip, label }
    assert_no_match(/\bNone\b/, row.text)

    get companies_path
    row = css_select("tr.table__row--clickable").find { |tr| tr.text.include?("Bare Co") }
    %w[Website Phone Tags].each { |label| assert_equal "", row.at_css("td[data-label='#{label}']").text.strip, label }

    get deals_path
    row = css_select("tr.table__row--clickable").find { |tr| tr.text.include?("Bare deal") }
    %w[Contact Tags].each { |label| assert_equal "", row.at_css("td[data-label='#{label}']").text.strip, label }
    assert_no_match(/\bNone\b/, row.text)
  end

  test "detail pages keep None beside a label" do
    get contact_path(Contact.create!(first_name: "Bare"))
    assert_match "None", response.body
  end

  test "a long value carries its full text in a title" do
    get contacts_path
    assert_select "td[data-label='Email'] .table__clip[title='#{contacts(:jordan).email}']", text: contacts(:jordan).email
    assert_select "a.table__name[title='Jordan Ellis']"
  end

  test "Updated is not a default column but stays a sort and a view column" do
    get contacts_path
    assert_select "th", text: "Updated", count: 0
    get contacts_path(sort: "updated_at")
    assert_select "th[aria-sort]", text: "Updated"
    view = SavedView.create!(shared: true, record_type: "Contact", name: "Recent", columns: %w[name updated_at])
    get contacts_path(saved_view: view.key)
    assert_select "th", text: "Updated"
  end

  test "an open stage on a list is plain text, with no dot" do
    get deals_path
    assert_select ".stage-label", text: "Qualified"
    assert_select ".stage-label__dot", count: 0
  end
end
