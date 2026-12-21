require "test_helper"

class DuplicatesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:member)) }

  test "lists duplicate contacts with merge and dismiss actions" do
    a = Contact.create!(first_name: "Pat", last_name: "One", email: "pat.dup@example.com", phone: "555-0101")
    b = Contact.create!(first_name: "Pat", last_name: "Two", email: "pat.dup@example.com", phone: "555-0102")

    get duplicates_path(record_type: "contacts")
    assert_response :success
    assert_select "h1", "Duplicate contacts"
    assert_select ".duplicate-pair__reason", text: /Same email/
    assert_select "a[href=?]", merge_contact_path(b, into: a.id), text: "Merge…"

    post dismiss_duplicate_path(record_type: "contacts"), params: { first_id: a.id, second_id: b.id }
    assert_redirected_to duplicates_path(record_type: "contacts")
    follow_redirect!
    assert_select ".duplicate-pair[data-pair='#{a.id}-#{b.id}']", 0
  end

  test "lists duplicate companies and shows empty state when none exist" do
    get duplicates_path(record_type: "companies")
    assert_response :success
    assert_select ".empty", text: /No likely duplicate companies found/

    a = Company.create!(name: "Beacon Works, Inc.", website: "https://beacon.example")
    b = Company.create!(name: "Beacon Works LLC", website: "http://www.beacon.example")

    get duplicates_path(record_type: "companies")
    assert_response :success
    assert_select ".duplicate-pair__reason", text: /Same website/
    assert_select "a[href=?]", merge_company_path(b, into: a.id), text: "Merge…"
  end

  test "contacts and companies lists offer Find duplicates in the more menu" do
    get contacts_path
    assert_select "a.menu__item[href='#{duplicates_path(record_type: 'contacts')}']", text: /Find duplicates/

    get companies_path
    assert_select "a.menu__item[href='#{duplicates_path(record_type: 'companies')}']", text: /Find duplicates/
  end
end
