require "test_helper"

class Rapport::Importer::RunnerTest < ActiveSupport::TestCase
  include Rapport::Importer

  def import(csv, type = "Contact", columns: nil, preview: false)
    file = CsvFile.parse(csv)
    mapping = columns ? Mapping.new(type, columns) : Mapping.guess(type, file.headers)
    (preview ? Preview : Runner).new(file, mapping, user: users(:owner)).call
  end

  def fixture_csv(name)
    file_fixture(name).read
  end

  test "creates contacts with every core and custom field type, tags and a company" do
    report = import(fixture_csv("contacts.csv"))
    assert report.ok?, report.error_lines.inspect
    assert_equal [ 3, 1 ], [ report.created, report.updated ]

    riley = Contact.find_by!(external_id: "cont-1001")
    assert_equal [ "Riley", "Quinn", "riley@lumen.example", "555-0201", "Founder" ],
      [ riley.first_name, riley.last_name, riley.email, riley.phone, riley.title ]
    assert_equal({ "account_tier" => "Enterprise", "priority_score" => 90, "renewal_date" => "2026-09-01" }, riley.custom_values)
    assert_equal %w[design vip], riley.tag_names
    assert_equal "Lumen Studio", riley.company.name

    avery = Contact.find_by!(external_id: "cont-1002")
    assert_equal companies(:harbor), avery.company, "links an existing company by name"
    assert_equal "Standard", avery.custom_values["account_tier"], "a select option matches whatever the case"

    jordan = contacts(:jordan).reload
    assert_equal "Operations Director", jordan.title
    assert_equal 85, jordan.custom_values["priority_score"]
    assert_equal "Web", jordan.custom_values["referral_source"], "a field the file does not have is kept"
  end

  test "the same file twice creates no duplicates and reports unchanged rows" do
    import(fixture_csv("contacts.csv"))
    counts = [ Contact.count, Company.count, Tag.count ]

    report = import(fixture_csv("contacts.csv"))
    assert_equal [ 0, 0, 4 ], [ report.created, report.updated, report.unchanged ]
    assert_equal counts, [ Contact.count, Company.count, Tag.count ]
  end

  test "import normalizes Unicode tag names to NFC" do
    csv = "External ID,First name,Tags\nuni-1,Alex,\"Caf\u00e9, Cafe\u0301\"\n"
    report = import(csv)
    assert_equal 1, report.created
    assert_equal [ "caf\u00e9" ], Contact.find_by!(external_id: "uni-1").tag_names
  end

  test "rows with nothing to match on always create" do
    csv = "First name,Phone\nNo,555-0177\n"
    2.times { assert_equal 1, import(csv).created }
    assert_equal 2, Contact.where(first_name: "No").count
  end

  test "bad rows are reported by line and do not stop the good ones" do
    report = import(fixture_csv("contacts_bad.csv"))
    assert_equal 1, report.created
    assert Contact.exists?(external_id: "cont-2001")
    assert_not Contact.exists?(external_id: "cont-2003")

    errors = report.errors.to_h { |r| [ r.line, r.messages.join("; ") ] }
    assert_equal [ 3, 4, 5, 6, 7 ], errors.keys
    assert_match "First name can't be blank", errors[3]
    assert_match "Renewal date must be a valid date", errors[4]
    assert_match "Account tier is not included in the list", errors[5]
    assert_match "external_id cont-2001 is already used on line 2", errors[6]
    assert_match "Email is invalid", errors[7]
  end

  test "a preview reports the same outcome and writes nothing" do
    before = [ Contact.count, Company.count, Tag.count, Contact.find(201).updated_at ]
    report = import(fixture_csv("contacts_bad.csv"), preview: true)
    assert_equal [ 1, 0, 5 ], [ report.created, report.updated, report.failed ]

    report = import(fixture_csv("contacts.csv"), preview: true)
    assert_equal [ 3, 1, 0 ], [ report.created, report.updated, report.failed ]
    assert_equal before, [ Contact.count, Company.count, Tag.count, Contact.find(201).updated_at ]
  end

  test "links a contact to a company by external id and reports an unknown one" do
    csv = "external_id,first_name,company_external_id\nc-1,Ana,comp-harbor\nc-2,Bo,comp-missing\n"
    report = import(csv)
    assert_equal companies(:harbor), Contact.find_by!(external_id: "c-1").company
    assert_equal [ [ 3, [ "no company has external_id comp-missing" ] ] ], report.errors.map { |r| [ r.line, r.messages ] }
  end

  test "imports companies and deals" do
    companies = "External ID,Name,Website,Region,Tags\nco-9,Kestrel Labs,https://kestrel.example,central,partner\n"
    assert import(companies, "Company").ok?
    kestrel = Company.find_by!(external_id: "co-9")
    assert_equal [ "Central", %w[partner] ], [ kestrel.custom_values["region"], kestrel.tag_names ]

    deals = <<~CSV
      External ID,Deal name,Amount,Stage,Contact external id,Company external id,Owner,Deal priority
      d-1,Kestrel pilot,"$12,500.00",#{stages(:proposal).name},cont-maya,co-9,member@example.com,
      d-2,Orphan,10,,cont-nobody,,,
      d-3,Nowhere,10,Moon,cont-maya,,,
    CSV
    report = import(deals, "Deal")
    deal = Deal.find_by!(external_id: "d-1")
    assert_equal [ 12_500, stages(:proposal), contacts(:maya), kestrel, users(:member) ],
      [ deal.value, deal.stage, deal.contact, deal.company, deal.owner ]
    assert_equal [ 3, 4 ], report.errors.map(&:line)
    assert_match "no contact has external_id cont-nobody", report.errors.first.messages.first
    assert_match "stage Moon is not in", report.errors.last.messages.first

    defaulted = import("name,contact_email\nWalk-in,maya@harborbooks.example\n", "Deal")
    assert defaulted.ok?
    assert_equal [ users(:owner), Pipeline.ordered.first.stages.first ], Deal.find_by!(name: "Walk-in").then { |d| [ d.owner, d.stage ] }
  end

  test "imported records are searchable" do
    import(fixture_csv("contacts.csv"))
    assert_includes Rapport::Search.query("Lumen").map(&:record_type), "Contact"
  end

  # Batch plan: one transaction per 100 rows, a savepoint per row, and the search
  # index written once per batch. About 15 seconds alone and over 70 on a machine
  # busy with other test runs; the bound below only catches a slowdown that
  # grows with the row count, so it is wide (RAPPORT_IMPORT_SECONDS_LIMIT moves it).
  IMPORT_SECONDS_LIMIT = Integer(ENV.fetch("RAPPORT_IMPORT_SECONDS_LIMIT", 300))

  test "imports 10,000 rows in batches of 100" do
    csv = +"external_id,first_name,last_name,email,priority_score\n"
    10_000.times { |i| csv << "bulk-#{i},First#{i},Last#{i},bulk#{i}@example.com,#{i}\n" }

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    # Inside the test's own transaction, each batch and each batch's index write is a first-level savepoint.
    transactions = 0
    counter = ->(*, payload) { transactions += 1 if payload[:sql] == "SAVEPOINT active_record_1" }
    report = ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { import(csv) }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_equal 10_000, report.created
    assert report.ok?
    assert_equal 10_000, Contact.where("external_id LIKE 'bulk-%'").count
    assert_equal 9_999, Contact.find_by!(external_id: "bulk-9999").custom_values["priority_score"]
    assert_operator elapsed, :<, IMPORT_SECONDS_LIMIT, "10,000 rows took #{elapsed.round(1)}s"
    assert_equal 2 * (10_000 / Rapport::Importer::Runner::BATCH_SIZE), transactions
    assert_equal [ "Contact", Contact.find_by!(external_id: "bulk-9999").id ], Rapport::Search.query("First9999").map { |r| [ r.record_type, r.record_id ] }.first
  end
end
