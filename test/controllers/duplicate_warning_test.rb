require "test_helper"

class DuplicateWarningTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:member)) }

  test "a second contact with an email is saved, with a quiet note that links the first" do
    assert_difference -> { Contact.count }, 1 do
      post contacts_path, params: { contact: { first_name: "Jordan", email: " JORDAN@northstar.example" } }
    end
    assert_redirected_to contact_path(Contact.last)
    follow_redirect!
    assert_select ".duplicate-note[role='status']", text: /There was already a contact with this email: Jordan Ellis\./
    assert_select ".duplicate-note a[href='#{contact_path(contacts(:jordan))}']", "Jordan Ellis"

    get contact_path(Contact.last)
    assert_select ".duplicate-note", 0, "only once"
  end

  test "a second company with a domain or a name is saved, with the same note" do
    [ { name: "North Star", website: "http://www.northstar.example/home" }, { name: "northstar supply", website: "" } ].each do |attrs|
      assert_difference -> { Company.count }, 1 do
        post companies_path, params: { company: attrs }
      end
      follow_redirect!
      assert_select ".duplicate-note a[href='#{company_path(companies(:northstar))}']", "Northstar Supply"
    end
  end

  test "an ordinary record gets no note" do
    post contacts_path, params: { contact: { first_name: "Pat", email: "pat@x.example" } }
    follow_redirect!
    assert_select ".duplicate-note", 0
    post contacts_path, params: { contact: { first_name: "Blank", email: "" } }
    follow_redirect!
    assert_select ".duplicate-note", 0
    post companies_path, params: { company: { name: "Alder", website: "https://facebook.com/alder" } }
    post companies_path, params: { company: { name: "Birch", website: "https://facebook.com/birch" } }
    follow_redirect!
    assert_select ".duplicate-note", 0
  end

  test "the form's check answers with a frame: what matches, archived marked, or nothing" do
    get duplicates_contacts_path(email: "Maya@harborbooks.example")
    assert_response :success
    assert_no_match "<html", response.body
    assert_select "turbo-frame#duplicates a[target='_blank'][href='#{contact_path(contacts(:maya))}']", "Maya Patel"

    get duplicates_contacts_path(email: "devon@cedarmill.example")
    assert_select "turbo-frame#duplicates a", "Devon Brooks (archived)"
    get duplicates_contacts_path(email: "nobody@x.example")
    assert_select "turbo-frame#duplicates > *", 0
    get duplicates_contacts_path
    assert_select "turbo-frame#duplicates > *", 0

    get duplicates_companies_path(name: "harbor books")
    assert_select "turbo-frame#duplicates a", "Harbor Books"
    get duplicates_companies_path(name: "Else", website: "harborbooks.example")
    assert_select "turbo-frame#duplicates a", "Harbor Books"
    get duplicates_companies_path(name: "50%_off", website: "not a site")
    assert_select "turbo-frame#duplicates > *", 0
  end

  test "only a new record's form checks, and a form that comes back keeps the warning" do
    get new_contact_path
    assert_select "form[data-controller='duplicate-check'] turbo-frame#duplicates"
    get edit_contact_path(contacts(:jordan))
    assert_select "turbo-frame#duplicates", 0
    assert_select "form[data-controller='duplicate-check']", 0

    post contacts_path, params: { contact: { first_name: "", email: "jordan@northstar.example" } }
    assert_response :unprocessable_entity
    assert_select "turbo-frame#duplicates .duplicate-note", text: /You can still save this one/
  end

  test "names are escaped" do
    Contact.create!(first_name: "<script>alert(1)</script>", email: "x@x.example")
    get duplicates_contacts_path(email: "x@x.example")
    assert_no_match "<script>", response.body
  end

  test "duplicate warning on new contact and company forms matches on phone digits" do
    existing_contact = Contact.create!(first_name: "Phone", last_name: "Match", phone: "+1 (555) 234-5678")
    existing_company = Company.create!(name: "Phone Co", phone: "(555) 876-5432")

    get duplicates_contacts_path(phone: "5552345678")
    assert_response :success
    assert_select "turbo-frame#duplicates a[href='#{contact_path(existing_contact)}']", "Phone Match"

    get duplicates_contacts_path(phone: "555-234") # fewer than 7 digits does not match
    assert_select "turbo-frame#duplicates > *", 0

    get duplicates_companies_path(phone: "+1 555.876.5432")
    assert_response :success
    assert_select "turbo-frame#duplicates a[href='#{company_path(existing_company)}']", "Phone Co"

    post contacts_path, params: { contact: { first_name: "Another", phone: "555.234.5678" } }
    follow_redirect!
    assert_select ".duplicate-note a[href='#{contact_path(existing_contact)}']", "Phone Match"
  end
end
