require "test_helper"
require "tmpdir"

class RapportDataDirTest < ActiveSupport::TestCase
  setup { @saved = ENV["RAPPORT_DATA"] }
  teardown { ENV["RAPPORT_DATA"] = @saved }

  test "defaults to storage/ in the app root" do
    ENV.delete("RAPPORT_DATA")
    assert_equal Rails.root.join("storage"), Rapport::DataDir.path
  end

  test "every database and upload root sits under RAPPORT_DATA when set" do
    Dir.mktmpdir do |dir|
      ENV["RAPPORT_DATA"] = dir
      Rails.application.config.database_configuration.slice("development", "test", "production").each do |env, config|
        configs = config.key?("database") ? [ config ] : config.values
        configs.each { |c| assert_under dir, c["database"], "#{env} database" }
      end
      storage = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/storage.yml"))
      storage.each { |name, service| assert_under dir, service["root"], "#{name} storage" }
    end
  end

  test "the running test database is under RAPPORT_DATA when set" do
    skip "RAPPORT_DATA not set" if @saved.blank?
    assert_under @saved, ActiveRecord::Base.connection_db_config.database, "test database"
    assert_under @saved, ActiveStorage::Blob.service.root, "test uploads"
  end

  private
    def assert_under(dir, path, what)
      roots = [ dir, File.realpath(dir) ].map { |d| d.chomp("/") }
      inside = roots.any? { |root| path.to_s == root || path.to_s.start_with?("#{root}/") }
      assert inside, "#{what} at #{path} is not under #{dir}"
    end
end
