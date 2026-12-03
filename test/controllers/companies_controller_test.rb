require "test_helper"

class CompaniesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "index lists active companies and supports archived filter and sorting" do
    get companies_path
    assert_response :success
    assert_select "a.table__name", text: /Northstar Supply/
    assert_select "a.table__name", text: /Cedar Mill/, count: 0

    get companies_path(archived: "1")
    assert_response :success
    assert_select "a.table__name", text: /Cedar Mill/
    assert_select "a.table__name", text: /Northstar Supply/, count: 0

    get companies_path(sort: "name", dir: "desc")
    assert_response :success
  end

  test "show, new, create, edit, update, archive, restore" do
    company = companies(:northstar)

    get company_path(company)
    assert_response :success
    assert_select "h1", "Northstar Supply"
    assert_select "a.table__name", text: /Jordan Ellis/

    get new_company_path
    assert_response :success

    assert_difference -> { Company.count }, 1 do
      post companies_path, params: {
        company: {
          name: "Summit Logistics",
          website: "https://summit.example",
          phone: "555-0188",
          address: "90 Oak Ave",
          external_id: "comp-summit",
          notes: "New partner."
        }
      }
    end
    created = Company.find_by!(external_id: "comp-summit")
    assert_redirected_to company_path(created)

    get edit_company_path(created)
    assert_response :success

    patch company_path(created), params: { company: { phone: "555-0177" } }
    assert_redirected_to company_path(created)
    assert_equal "555-0177", created.reload.phone

    patch archive_company_path(created)
    assert_redirected_to company_path(created)
    assert created.reload.archived?

    patch restore_company_path(created)
    assert_redirected_to company_path(created)
    assert created.reload.active?
  end

  test "invalid create and update return 422" do
    post companies_path, params: { company: { name: "" } }
    assert_response :unprocessable_entity

    patch company_path(companies(:northstar)), params: { company: { website: "ftp://bad" } }
    assert_response :unprocessable_entity
  end

  test "there is no destroy route for companies" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/companies/#{companies(:northstar).id}", method: :delete)
    end
  end
end
