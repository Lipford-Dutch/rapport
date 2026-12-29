require "test_helper"

module Api
  module V1
    class UpsertConcurrencyTest < ActionDispatch::IntegrationTest
      self.use_transactional_tests = false

      setup do
        @user = users(:owner)
        @created_contact_emails = []
        @created_company_names = []
      end

      teardown do
        Contact.where(email: @created_contact_emails).destroy_all if @created_contact_emails.any?
        Company.where(name: @created_company_names).destroy_all if @created_company_names.any?
        ActiveRecord::Base.connection.execute("DELETE FROM search_entries")
      end

      test "an upsert that changes an existing contact publishes its update after commit" do
        email = "upsert-event@example.com"
        @created_contact_emails << email
        contact = Contact.create!(first_name: "Ada", email: email)
        cursor = DomainEvent.maximum(:id)

        result = Rapport::Records.upsert("contact", { email: email, phone: "555-0135" }, actor: @user)

        assert_equal "updated", result[:action]
        assert_equal "555-0135", result[:record][:phone]
        events = DomainEvent.since(cursor).where(event_type: "contact.updated", subject_id: contact.id)
        assert_equal 1, events.count
        assert_includes events.sole.payload.fetch("changed_fields"), "phone"
      end

      test "parallel contact upserts by email create only one contact" do
        email = "concurrent-upsert-#{SecureRandom.hex(6)}@example.com"
        @created_contact_emails << email

        barrier = Queue.new
        ready = Queue.new

        threads = 4.times.map do |i|
          Thread.new do
            Rails.application.executor.wrap do
              ready << true
              barrier.pop
              Rapport::Records.upsert(
                "contact",
                { "first_name" => "Upsert#{i}", "last_name" => "Race", "email" => email },
                actor: @user
              )
            end
          end
        end

        4.times { ready.pop }
        4.times { barrier << true }
        results = threads.map(&:value)

        assert_equal 1, Contact.where("LOWER(email) = ?", email).count,
          "Expected exactly 1 contact after 4 parallel upserts by email"
        assert_equal 1, results.count { |r| r[:action] == "created" }
        assert_equal 3, results.count { |r| r[:action] == "updated" }
      end

      test "parallel company upserts by name create only one company" do
        name = "Concurrent Corp #{SecureRandom.hex(6)}"
        @created_company_names << name

        barrier = Queue.new
        ready = Queue.new

        threads = 4.times.map do |i|
          Thread.new do
            Rails.application.executor.wrap do
              ready << true
              barrier.pop
              Rapport::Records.upsert(
                "company",
                { "name" => name, "notes" => "run #{i}" },
                actor: @user
              )
            end
          end
        end

        4.times { ready.pop }
        4.times { barrier << true }
        results = threads.map(&:value)

        assert_equal 1, Company.where("LOWER(TRIM(name)) = ?", name.downcase).count,
          "Expected exactly 1 company after 4 parallel upserts by name"
        assert_equal 1, results.count { |r| r[:action] == "created" }
        assert_equal 3, results.count { |r| r[:action] == "updated" }
      end
    end
  end
end
