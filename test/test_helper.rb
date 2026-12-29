ENV["RAILS_ENV"] ||= "test"
ENV["RAPPORT_TIME_ZONE"] ||= "UTC"
ENV["RAPPORT_CONFIG"] ||= File::NULL
require_relative "../config/environment"
require "rails/test_help"
require "tmpdir"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/link_test_helper"
require_relative "test_helpers/import_lock_test_helper"

# Even a sign-in sweeps imports. Give each fork its own uploads for this run.
imports = Pathname.new(Dir.mktmpdir("rapport-test-imports"))
Rapport::Importer::Upload.define_singleton_method(:root) { imports.join(Process.pid.to_s) }
Minitest.after_run { FileUtils.remove_entry(imports) }

# Files attached in tests are of no use to the next run.
test_uploads = Rapport::DataDir.path("test_uploads")
Minitest.after_run { FileUtils.rm_rf(test_uploads) }

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all DB fixtures in test/fixtures/*.yml (excluding files/ and packs/).
    fixture_root = Rails.root.join("test/fixtures").to_s
    fixture_names = Dir["#{fixture_root}/**/*.yml"]
      .reject { |f| f.start_with?("#{fixture_root}/files/", "#{fixture_root}/packs/") }
      .map { |f| f.delete_prefix("#{fixture_root}/").delete_suffix(".yml") }
      .sort
    fixtures(*fixture_names)

    # Removes every user, and first the records that must have an owner, for first-run tests.
    def delete_all_users
      Activity.delete_all
      Task.delete_all
      DealStageChange.delete_all
      Deal.delete_all
      Session.delete_all
      User.delete_all
    end
  end
end
