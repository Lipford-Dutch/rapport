ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "test_helpers/session_test_helper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Removes every user, and first the records that must have an owner, for first-run tests.
    def delete_all_users
      Activity.delete_all
      Task.delete_all
      Deal.delete_all
      Session.delete_all
      User.delete_all
    end
  end
end
