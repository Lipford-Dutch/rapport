require "test_helper"

class GeneralSettingsControllerTest < ActionDispatch::IntegrationTest
  NBSP = Rapport::Money::NBSP

  test "only an owner opens or changes the general settings" do
    sign_in_as(users(:member))
    get general_settings_path
    assert_response :forbidden
    patch general_settings_path, params: { settings: { currency: "EUR" } }
    assert_response :forbidden
    assert_nil WorkspaceSetting.get("currency")
  end

  test "an owner picks a currency and every amount is written with it" do
    sign_in_as(users(:owner))
    get general_settings_path
    assert_select "select#settings_currency option[selected]", text: "US dollar (USD)"

    patch general_settings_path, params: { settings: { currency: "EUR" } }
    assert_redirected_to general_settings_path
    assert_equal "EUR", WorkspaceSetting.get("currency")

    get deal_path(deals(:renewal))
    assert_match "4.200,00#{NBSP}€", response.body
    assert_no_match "$4,200.00", response.body
    get deals_path
    assert_select "td[data-label='Value']", text: "4.200,00#{NBSP}€"
    get deal_board_path
    assert_select ".deal__amount", text: "4.200,00#{NBSP}€"
    get reports_path
    assert_select "[data-metric='open-value']", text: "4.200,00#{NBSP}€"
  end

  test "a code that is not on the list is refused" do
    sign_in_as(users(:owner))
    patch general_settings_path, params: { settings: { currency: "XYZ" } }
    assert_response :unprocessable_entity
    assert_select ".flash, [role='alert']", text: /Choose a currency/
    assert_nil WorkspaceSetting.get("currency")
  end

  test "an owner sets the business name and phone that templates fill in" do
    sign_in_as(users(:owner))
    get general_settings_path
    assert_select "input#settings_business_name"
    assert_select "input#settings_business_phone"

    patch general_settings_path, params: { settings: { business_name: " Northside Outfitters ", business_phone: "555-0199" } }
    assert_redirected_to general_settings_path
    assert_equal "Northside Outfitters", WorkspaceSetting.get("business_name")
    assert_equal "555-0199", WorkspaceSetting.get("business_phone")
    assert_equal "USD", Rapport::Money.code, "saving the business leaves the currency alone"

    get general_settings_path
    assert_select "input#settings_business_name[value=?]", "Northside Outfitters"
    assert_select "title", text: /General settings/
    assert_select ".sidebar"
    assert_no_match "Northside Outfitters", css_select(".sidebar").map(&:text).join, "the sidebar is unchanged"

    patch general_settings_path, params: { settings: { business_name: "", business_phone: "" } }
    assert_nil WorkspaceSetting.get("business_name")
    assert_nil WorkspaceSetting.get("business_phone")
  end

  test "a business phone that is not a phone number is refused and nothing is stored" do
    sign_in_as(users(:owner))
    patch general_settings_path, params: { settings: { business_name: "Northside", business_phone: "call us maybe" } }
    assert_response :unprocessable_entity
    assert_select ".flash, [role='alert']", text: /Business phone must be a phone number/
    assert_select "input#settings_business_phone[value=?]", "call us maybe"
    assert_nil WorkspaceSetting.get("business_name")
  end

  test "a member cannot set the business" do
    sign_in_as(users(:member))
    patch general_settings_path, params: { settings: { business_name: "Mine" } }
    assert_response :forbidden
    assert_nil WorkspaceSetting.get("business_name")
  end
end
