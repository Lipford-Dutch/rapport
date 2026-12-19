require "test_helper"

class RapportSettingsTest < ActiveSupport::TestCase
  Settings = Rapport::Settings

  test "RAPPORT_URL accepts only an optional HTTP origin" do
    assert_nil Settings.url({})
    assert_nil Settings.url("RAPPORT_URL" => "")
    %w[https://crm.example.org http://localhost:3000 http://[::1]:8080].each do |url|
      assert_equal url, Settings.url("RAPPORT_URL" => url)
    end
    %w[bad https:// ftp://host https://user:pass@host https://@host https://host%20 https://host/ https://host/path
       https://host?query https://host#fragment http://host:65536 http://host:].each do |url|
      assert_raises(Settings::Error, url) { Settings.url("RAPPORT_URL" => url) }
    end
  end

  test "SECRET_KEY_BASE is required and the message says how to make one" do
    assert_equal "a" * 64, Settings.secret_key_base("SECRET_KEY_BASE" => "a" * 64)
    [ {}, { "SECRET_KEY_BASE" => "  " }, { "SECRET_KEY_BASE" => "short" } ].each do |env|
      error = assert_raises(Settings::Error) { Settings.secret_key_base(env) }
      assert_match "openssl rand -hex 64", error.message
      assert_match "SECRET_KEY_BASE", error.message
    end
  end

  test "time zone: RAPPORT_TIME_ZONE, else TZ, else machine zone from /etc/localtime, else UTC" do
    mac_zone = -> { "/var/db/timezone/zoneinfo/America/Los_Angeles" }
    linux_zone = -> { "/usr/share/zoneinfo/America/New_York" }
    posix_zone = -> { "/usr/share/zoneinfo/posix/Asia/Tokyo" }
    unknown_zone = -> { "/usr/share/zoneinfo/Mars/Olympus" }
    no_zone = -> { nil }

    assert_equal "America/Chicago", Settings.time_zone({ "RAPPORT_TIME_ZONE" => "America/Chicago", "TZ" => "Europe/Paris" }, linux_zone)
    assert_equal "Central Time (US & Canada)", Settings.time_zone({ "RAPPORT_TIME_ZONE" => "Central Time (US & Canada)" }, linux_zone)
    assert_equal "Europe/Paris", Settings.time_zone({ "TZ" => "Europe/Paris" }, linux_zone)
    assert_equal "Europe/Paris", Settings.time_zone({ "TZ" => ":Europe/Paris" }, linux_zone)
    assert_equal "UTC", Settings.time_zone({ "TZ" => "Not/AZone" }, linux_zone)
    assert_equal "America/Los_Angeles", Settings.time_zone({}, mac_zone)
    assert_equal "America/New_York", Settings.time_zone({}, linux_zone)
    assert_equal "Asia/Tokyo", Settings.time_zone({}, posix_zone)
    assert_equal "UTC", Settings.time_zone({}, unknown_zone)
    assert_equal "UTC", Settings.time_zone({}, no_zone)

    error = assert_raises(Settings::Error) { Settings.time_zone({ "RAPPORT_TIME_ZONE" => "Mars/Olympus" }, linux_zone) }
    assert_match "RAPPORT_TIME_ZONE=Mars/Olympus is not a time zone", error.message
  end

  test "a US evening is still today in the configured zone, and timestamps stay UTC" do
    travel_to Time.utc(2026, 12, 4, 2, 30) do
      task = Time.use_zone("UTC") { Task.create!(title: "Call back", due_on: Date.new(2026, 12, 3), owner: users(:owner)) }
      assert task.overdue?(Time.use_zone("UTC") { Date.current }), "in UTC it is already tomorrow"

      Time.use_zone(Settings.time_zone("RAPPORT_TIME_ZONE" => "America/Chicago")) do
        assert_equal Date.new(2026, 12, 3), Date.current
        refute task.overdue?(Date.current)
        stored = Task.connection.select_value("SELECT created_at FROM tasks WHERE id = #{task.id.to_i}")
        assert_match(/\A2026-12-04 02:30/, stored.to_s)
      end
    end
    assert_equal Settings.time_zone, Rails.application.config.time_zone
  end

  test "RAPPORT_HOSTS is a comma-separated list; empty allows any host" do
    assert_equal [ "crm.example.com", ".example.org" ], Settings.hosts("RAPPORT_HOSTS" => " crm.example.com, .example.org ,")
    assert_equal [], Settings.hosts({})
  end

  test "assume SSL is on unless switched off" do
    assert Settings.assume_ssl?({})
    assert Settings.assume_ssl?("RAPPORT_ASSUME_SSL" => "true")
    %w[false FALSE 0 no off].each { |word| refute Settings.assume_ssl?("RAPPORT_ASSUME_SSL" => word), word }
  end
end
