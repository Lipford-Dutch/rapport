require "test_helper"

class RapportDuplicatesFinderTest < ActiveSupport::TestCase
  test "contact rules find email, phone digits (7+), and same name + company, strongest first" do
    company = companies(:northstar)
    other_company = companies(:harbor)

    # Rule 3: same full name and same company
    name_a = Contact.create!(first_name: "Casey", last_name: "Rivera", company: company)
    name_b = Contact.create!(first_name: "casey", last_name: "rivera", company: company)
    # Different company should not match
    Contact.create!(first_name: "Casey", last_name: "Rivera", company: other_company)

    # Rule 2: same phone digits (7+)
    phone_a = Contact.create!(first_name: "Morgan", last_name: "One", phone: "+1 (555) 412-9000")
    phone_b = Contact.create!(first_name: "Taylor", last_name: "Two", phone: "555.412.9000")
    # Fewer than 7 digits should not match
    Contact.create!(first_name: "Short", last_name: "One", phone: "555-123")
    Contact.create!(first_name: "Short", last_name: "Two", phone: "555123")

    # Rule 1: same email (strongest)
    email_a = Contact.create!(first_name: "Alex", last_name: "A", email: "dup@example.com")
    email_b = Contact.create!(first_name: "Alex", last_name: "B", email: "DUP@example.com")

    pairs = Rapport::DuplicatesFinder.find("Contact").records
    ids = pairs.map { |p| [ p.first.id, p.second.id ] }

    email_idx = ids.index([ email_a.id, email_b.id ])
    phone_idx = ids.index([ phone_a.id, phone_b.id ])
    name_idx = ids.index([ name_a.id, name_b.id ])

    assert email_idx && phone_idx && name_idx, "expected all three pairs in #{ids.inspect}"
    assert_operator email_idx, :<, phone_idx
    assert_operator phone_idx, :<, name_idx

    assert_equal [ "Same email" ], pairs[email_idx].reasons
    assert_equal [ "Same phone" ], pairs[phone_idx].reasons
    assert_equal [ "Same name and company" ], pairs[name_idx].reasons
  end

  test "company rules find website host, phone digits, and normalized name without suffixes, strongest first" do
    # Rule 3: same name ignoring case, punctuation and legal suffixes
    name_a = Company.create!(name: "Summit Builders, Inc.")
    name_b = Company.create!(name: "summit-builders L.L.C.")

    # Rule 2: same phone digits
    phone_a = Company.create!(name: "Alpha Co", phone: "(555) 700-8000")
    phone_b = Company.create!(name: "Beta Co", phone: "+1 555-700-8000")

    # Rule 1: same website host (shared hosts like facebook.com ignored)
    site_a = Company.create!(name: "Westside A", website: "https://www.westside.example/home")
    site_b = Company.create!(name: "Westside B", website: "http://westside.example:8080/contact")
    Company.create!(name: "FB One", website: "https://facebook.com/fbone")
    Company.create!(name: "FB Two", website: "https://facebook.com/fbtwo")

    pairs = Rapport::DuplicatesFinder.find("Company").records
    ids = pairs.map { |p| [ p.first.id, p.second.id ] }

    site_idx = ids.index([ site_a.id, site_b.id ])
    phone_idx = ids.index([ phone_a.id, phone_b.id ])
    name_idx = ids.index([ name_a.id, name_b.id ])

    assert site_idx && phone_idx && name_idx, "expected all three company pairs in #{ids.inspect}"
    assert_operator site_idx, :<, phone_idx
    assert_operator phone_idx, :<, name_idx
    assert_equal [ "Same website" ], pairs[site_idx].reasons
    assert_equal [ "Same phone" ], pairs[phone_idx].reasons
    assert_equal [ "Same name" ], pairs[name_idx].reasons
    assert_not pairs.any? { |p| p.first.name == "FB One" || p.second.name == "FB Two" }
  end

  test "archived records and dismissed pairs are excluded" do
    a = Contact.create!(first_name: "Sam", last_name: "One", email: "same@example.com")
    b = Contact.create!(first_name: "Sam", last_name: "Two", email: "same@example.com")
    c = Contact.create!(first_name: "Sam", last_name: "Three", email: "same@example.com")
    c.archive!

    pairs = Rapport::DuplicatesFinder.find("Contact").records
    assert_includes pairs.map { |p| [ p.first.id, p.second.id ] }, [ a.id, b.id ]
    assert_not pairs.any? { |p| p.first.id == c.id || p.second.id == c.id }

    # Dismiss in reverse order to verify canonicalization and idempotency.
    DismissedDuplicate.dismiss!(record_type: "Contact", first_id: b.id, second_id: a.id, by: users(:member))
    DismissedDuplicate.dismiss!(record_type: "Contact", first_id: a.id, second_id: b.id, by: users(:member))

    after = Rapport::DuplicatesFinder.find("Contact").records
    assert_not_includes after.map { |p| [ p.first.id, p.second.id ] }, [ a.id, b.id ]
  end

  test "stays fast with 50,000 contacts" do
    now = Time.current
    company_id = companies(:northstar).id

    # Bulk-insert 50,000 unique contacts without triggering per-row search indexing.
    Rapport::Search.deferring do
      50.times do |batch|
        base = batch * 1000
        rows = Array.new(1000) do |i|
          n = base + i
          {
            first_name: "Perf#{n}",
            last_name: "User#{n}",
            email: "perf#{n}@bulk.example",
            phone: format("555-%03d-%04d", (n / 10000) + 200, n % 10000),
            company_id: (n % 5 == 0 ? company_id : nil),
            created_at: now,
            updated_at: now
          }
        end
        Contact.insert_all!(rows)
      end

      # Plant one duplicate pair for each rule.
      Contact.insert_all!([
        { first_name: "DupEmailA", last_name: "X", email: "planted@bulk.example", phone: nil, company_id: nil, created_at: now, updated_at: now },
        { first_name: "DupEmailB", last_name: "Y", email: "planted@bulk.example", phone: nil, company_id: nil, created_at: now, updated_at: now },
        { first_name: "DupPhoneA", last_name: "X", email: nil, phone: "+1 (800) 555-9876", company_id: nil, created_at: now, updated_at: now },
        { first_name: "DupPhoneB", last_name: "Y", email: nil, phone: "800.555.9876", company_id: nil, created_at: now, updated_at: now },
        { first_name: "Planted", last_name: "Person", email: nil, phone: nil, company_id: company_id, created_at: now, updated_at: now },
        { first_name: "Planted", last_name: "Person", email: nil, phone: nil, company_id: company_id, created_at: now, updated_at: now }
      ])
    end

    assert_operator Contact.count, :>=, 50_000

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    page = Rapport::DuplicatesFinder.find("Contact", page: 1, per_page: 25)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_operator elapsed, :<, 5.0, "expected 50,000-contact duplicate scan to finish in < 5s, took #{elapsed.round(2)}s"
    reasons = page.records.flat_map(&:reasons)
    assert_includes reasons, "Same email"
    assert_includes reasons, "Same phone"
    assert_includes reasons, "Same name and company"
  end
end
