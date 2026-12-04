require "test_helper"

class RapportSettingsTest < ActiveSupport::TestCase
  Settings = Rapport::Settings

  test "SECRET_KEY_BASE is required and the message says how to make one" do
    assert_equal "a" * 64, Settings.secret_key_base("SECRET_KEY_BASE" => "a" * 64)
    [ {}, { "SECRET_KEY_BASE" => "  " }, { "SECRET_KEY_BASE" => "short" } ].each do |env|
      error = assert_raises(Settings::Error) { Settings.secret_key_base(env) }
      assert_match "openssl rand -hex 64", error.message
      assert_match "SECRET_KEY_BASE", error.message
    end
  end

  test "time zone: RAPPORT_TIME_ZONE, else a TZ Rails knows, else UTC" do
    assert_equal "America/Chicago", Settings.time_zone("RAPPORT_TIME_ZONE" => "America/Chicago", "TZ" => "Europe/Paris")
    assert_equal "Central Time (US & Canada)", Settings.time_zone("RAPPORT_TIME_ZONE" => "Central Time (US & Canada)")
    assert_equal "Europe/Paris", Settings.time_zone("TZ" => "Europe/Paris")
    assert_equal "Europe/Paris", Settings.time_zone("TZ" => ":Europe/Paris")
    assert_equal "UTC", Settings.time_zone("TZ" => "Not/AZone")
    assert_equal "UTC", Settings.time_zone({})

    error = assert_raises(Settings::Error) { Settings.time_zone("RAPPORT_TIME_ZONE" => "Mars/Olympus") }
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
