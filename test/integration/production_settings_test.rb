require "test_helper"

# The middleware production runs, built with the options production.rb takes
# from Rapport::Settings: forced HTTPS and the host allow-list, /up exempt.
class ProductionSettingsTest < ActiveSupport::TestCase
  APP = ->(_env) { [ 200, { "content-type" => "text/plain", "set-cookie" => "session_id=1; path=/; httponly; samesite=lax" }, [ "ok" ] ] }

  def request(app, url, host: "crm.example.com")
    Rack::MockRequest.new(app).get(url, "HTTP_HOST" => host)
  end

  test "plain HTTP is redirected to HTTPS except the health check" do
    app = ActionDispatch::SSL.new(APP, **Rapport::Settings.ssl_options)

    response = request(app, "http://crm.example.com/contacts")
    assert_equal 301, response.status
    assert_equal "https://crm.example.com/contacts", response.location

    assert_equal 200, request(app, "http://crm.example.com/up").status
  end

  test "over HTTPS cookies are secure, HttpOnly and SameSite=Lax, with HSTS" do
    app = ActionDispatch::SSL.new(APP, **Rapport::Settings.ssl_options)
    response = request(app, "https://crm.example.com/contacts")
    cookie = Array(response.headers["set-cookie"]).join("\n").downcase
    assert_includes cookie, "secure"
    assert_includes cookie, "httponly"
    assert_includes cookie, "samesite=lax"
    assert_match "max-age=", response.headers["strict-transport-security"]
  end

  test "RAPPORT_HOSTS refuses a misrouted Host header but not the health check" do
    hosts = Rapport::Settings.hosts("RAPPORT_HOSTS" => "crm.example.com")
    app = ActionDispatch::HostAuthorization.new(APP, hosts, **Rapport::Settings.host_authorization)

    assert_equal 200, request(app, "/contacts").status
    assert_equal 403, request(app, "/contacts", host: "evil.example.net").status
    assert_equal 200, request(app, "/up", host: "10.0.0.5").status
  end

  test "production.rb takes these settings from Rapport::Settings" do
    source = Rails.root.join("config/environments/production.rb").read
    [ "config.secret_key_base = Rapport::Settings.secret_key_base", "config.assume_ssl = Rapport::Settings.assume_ssl?",
      "config.force_ssl = Rapport::Settings.assume_ssl?", "config.ssl_options = Rapport::Settings.ssl_options",
      "config.hosts = Rapport::Settings.hosts", "config.host_authorization = Rapport::Settings.host_authorization",
      "config.cache_store = :solid_cache_store" ].each { |line| assert_includes source, line }
  end
end
