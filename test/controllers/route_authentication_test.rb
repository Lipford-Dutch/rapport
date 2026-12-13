require "test_helper"

# Iterates every application route so any new route added without authentication fails CI.
class RouteAuthenticationTest < ActionDispatch::IntegrationTest
  PUBLIC_ENDPOINTS = [
    "rails/health#show",
    "rails/pwa#manifest",
    "setup#new",
    "setup#create",
    "sessions#new",
    "sessions#create",
    "calendar_feeds#show", # authenticated by the private token in its path
    "inbound_hooks#create", # authenticated by the private token in its path + optional HMAC
    "discovery#llms_txt",  # public zero-PII agent discovery
    "discovery#well_known" # public zero-PII agent discovery
  ].freeze

  SAMPLE_IDS = {
    "contacts" => 201,
    "companies" => 101,
    "users" => 2,
    "custom_fields" => 301,
    "bulk_edits" => "contacts"
  }.freeze

  test "every non-public route redirects unauthenticated requests to sign-in" do
    checked = 0

    Rails.application.routes.routes.each do |route|
      controller = route.defaults[:controller]
      action = route.defaults[:action]
      next if controller.blank? || action.blank?
      next if controller.start_with?("rails/", "active_storage/", "action_mailbox/", "turbo/")

      endpoint = "#{controller}##{action}"
      next if PUBLIC_ENDPOINTS.include?(endpoint)

      verb = route.verb.to_s.split("|").first
      next if verb.blank?

      path = route.path.spec.to_s
        .sub("(.:format)", "")
        .gsub(/:[a-z_]+/, (SAMPLE_IDS[controller] || 1).to_s)

      process(verb.downcase.to_sym, path)
      if controller == "mcp" || controller.start_with?("api/")
        assert_response :unauthorized, "Expected #{verb} #{path} (#{endpoint}) to return 401 without a Bearer token"
      else
        assert_redirected_to new_session_path, "Expected #{verb} #{path} (#{endpoint}) to require authentication"
      end
      checked += 1
    end

    assert_operator checked, :>, 0, "Expected to check at least one protected route"
  end
end
