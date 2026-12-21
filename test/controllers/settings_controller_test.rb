require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  OWNER_ONLY_URLS = %w[/settings/general /users /custom_fields /pipelines /packs /webhooks /inbound_webhooks /settings/connected_apps].freeze

  test "an owner sees every section, and the sidebar has one Settings entry" do
    sign_in_as(users(:owner))
    get settings_path
    assert_response :success
    assert_select "h1", "Settings"
    assert_select ".settings-index__label", count: SettingsHelper::SETTINGS_SECTIONS.size + 1
    assert_select ".settings-index li:first-child .settings-index__label", "General"
    %w[General Users Custom\ fields Pipelines Packs API\ &\ Agents Webhooks Connected\ apps].each do |label|
      assert_select ".settings-index__label", label
    end
    assert_select ".sidebar a[href='#{settings_path}'][aria-current=page]", text: "Settings"
    assert_select ".sidebar a[href='#{users_path}']", count: 0
    assert_select ".sidebar .theme-switcher", count: 0
  end

  test "a member sees only the sections a member may use" do
    sign_in_as(users(:member))
    get settings_path
    assert_response :success
    assert_select ".settings-index__label", text: "API & Agents"
    assert_select ".settings-index__label", text: "Users", count: 0
    assert_select ".settings-index__label", text: "Webhooks", count: 0
  end

  test "every old settings address still answers, inside Settings" do
    sign_in_as(users(:owner))
    (OWNER_ONLY_URLS + %w[/settings/api]).each do |url|
      get url
      assert_response :success, url
      assert_select ".settings-nav a[aria-current=page]", 1, url
      assert_select ".breadcrumb a[href='#{settings_path}']", "Settings", url
      assert_select ".sidebar a[href='#{settings_path}'][aria-current=page]", 1, url
    end
  end

  test "a member who opens an owner-only page gets a page that says so, with status 403" do
    sign_in_as(users(:member))
    OWNER_ONLY_URLS.each do |url|
      get url
      assert_response :forbidden, url
      assert_select "h1", "Only owners can open this"
      assert_select ".error-page", text: /#{Regexp.escape(users(:owner).name)}/
      assert_select ".sidebar"
      assert_select ".error-page a[href='#{root_path}']"
      assert_select ".settings-nav", 0
    end
  end

  test "JSON and Turbo Stream requests from a member keep a bare 403" do
    sign_in_as(users(:member))
    get users_path, headers: { "Accept" => "application/json" }
    assert_response :forbidden
    assert_empty response.body

    patch promote_user_path(users(:member)), as: :turbo_stream
    assert_response :forbidden
    assert_empty response.body
  end

  test "a record that does not exist renders an in-app page with status 404" do
    sign_in_as(users(:owner))
    get contact_path(id: 9_999_999)
    assert_response :not_found
    assert_select ".sidebar"
    assert_select "h1", "That page is not here"

    get edit_custom_field_path(id: 9_999_999)
    assert_response :not_found
    assert_select "h1", "That page is not here"
  end

  test "settings pages share one shape: a heading, a list, and one add action that leads to its form" do
    sign_in_as(users(:owner))
    { users_path => "add-member", webhooks_path => "add-webhook", inbound_webhooks_path => "add-inbound-webhook",
      api_tokens_path => "add-token" }.each do |path, anchor|
      get path
      assert_select ".page-heading .actions a.button--primary[href='##{anchor}'][data-turbo=false]", 1, path
      assert_select "section##{anchor} form", 1, path
    end
    get inbound_webhooks_path
    assert_select "nav[aria-label='Webhook direction'] a[aria-current=page]", "Inbound"
  end
end
