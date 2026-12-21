require "test_helper"

class PickersControllerTest < ActionDispatch::IntegrationTest
  test "requires authentication" do
    get record_picker_path(kind: "contacts"), as: :json
    assert_redirected_to new_session_path
  end

  test "searches active contacts by name, email and caps results at 20" do
    sign_in_as(users(:owner))
    archived = Contact.create!(first_name: "Archived", last_name: "Match", email: "archived@example.com")
    archived.archive!

    25.times do |i|
      Contact.create!(first_name: "Scale#{i.to_s.rjust(2, '0')}", last_name: "Person")
    end

    get record_picker_path(kind: "contacts"), as: :json
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal PickersController::LIMIT, body["results"].size

    get record_picker_path(kind: "contacts", q: "maya@harbor"), as: :json
    assert_response :success
    results = JSON.parse(response.body)["results"]
    assert_equal [ contacts(:maya).id ], results.map { |r| r["id"] }
    assert_equal "Maya Patel", results.first["label"]
    assert_includes results.first["subtitle"], "Harbor Books"

    get record_picker_path(kind: "contacts", q: "Archived"), as: :json
    assert_response :success
    assert_empty JSON.parse(response.body)["results"]
  end

  test "searches active companies and ranks prefix matches first" do
    sign_in_as(users(:owner))
    contains = Company.create!(name: "Old Northstar Supply")
    archived = Company.create!(name: "Northstar Archived")
    archived.archive!

    get record_picker_path(kind: "companies", q: "northstar"), as: :json
    assert_response :success
    results = JSON.parse(response.body)["results"]
    assert_equal [ companies(:northstar).id, contains.id ], results.map { |r| r["id"] }
    assert_not_includes results.map { |r| r["id"] }, archived.id
  end

  test "returns 404 for unknown picker kinds" do
    sign_in_as(users(:owner))
    get record_picker_path(kind: "deals"), as: :json
    assert_response :not_found
  end

  test "deal and contact forms do not dump every contact or company into the HTML" do
    sign_in_as(users(:owner))
    sentinel_company = Company.create!(name: "HiddenScaleCompany999")
    sentinel_contact = Contact.create!(first_name: "HiddenScaleContact999")

    get new_deal_path
    assert_response :success
    assert_not_includes response.body, sentinel_company.name
    assert_not_includes response.body, sentinel_contact.first_name
    assert_select "input[role='combobox'][id='deal_contact_id']"
    assert_select "input[role='combobox'][id='deal_company_id']"

    get new_contact_path
    assert_response :success
    assert_not_includes response.body, sentinel_company.name
    assert_select "input[role='combobox'][id='contact_company_id']"
  end

  test "pickers treat %, _ and backslash as text" do
    sign_in_as(users(:owner))
    odd = Contact.create!(first_name: "50% off_deal", last_name: "A\\B")
    Contact.create!(first_name: "500 offXdeal", last_name: "AB")
    odd_co = Company.create!(name: "50% off_co \\ ltd")
    Company.create!(name: "500 offXco ltd")

    [ "50%", "off_", "a\\" ].each do |q|
      get record_picker_path(kind: "contacts", q: q), as: :json
      assert_equal [ odd.id ], JSON.parse(response.body)["results"].map { |r| r["id"] }, q
    end
    [ "50%", "off_", "\\" ].each do |q|
      get record_picker_path(kind: "companies", q: q), as: :json
      assert_equal [ odd_co.id ], JSON.parse(response.body)["results"].map { |r| r["id"] }, q
    end

    odd_deal = Deal.create!(name: "50% off_plan", contact: contacts(:jordan), owner: users(:owner), stage: stages(:lead), pipeline: pipelines(:default))
    Deal.create!(name: "500 offXplan", contact: contacts(:jordan), owner: users(:owner), stage: stages(:lead), pipeline: pipelines(:default))
    [ "50%", "off_" ].each do |q|
      get record_picker_path(kind: "subjects", q: q), as: :json
      ids = JSON.parse(response.body)["results"].map { |r| r["id"] }
      assert_includes ids, "Deal:#{odd_deal.id}", q
      assert_not_includes ids, "Deal:#{Deal.find_by!(name: '500 offXplan').id}", q
    end
  end

  test "pickers find contacts and companies by phone digits regardless of punctuation" do
    sign_in_as(users(:owner))
    contact = Contact.create!(first_name: "Dial", last_name: "Tone", phone: "+1 (555) 123-0120")
    company = Company.create!(name: "Dialtone Co", phone: "555-0199")

    [ "5551230120", "1230120", "15551230120", "(555) 123-0120" ].each do |q|
      get record_picker_path(kind: "contacts", q: q), as: :json
      assert_response :success
      assert_includes JSON.parse(response.body)["results"].map { |r| r["id"] }, contact.id, "expected contact for #{q.inspect}"
    end

    [ "5550199", "555-0199" ].each do |q|
      get record_picker_path(kind: "companies", q: q), as: :json
      assert_response :success
      assert_includes JSON.parse(response.body)["results"].map { |r| r["id"] }, company.id, "expected company for #{q.inspect}"
    end
  end
end
