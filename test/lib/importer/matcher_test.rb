require "test_helper"

# Rows that match an existing record without its external_id, so an export from
# another CRM updates what is here instead of copying it.
class Rapport::Importer::MatcherTest < ActiveSupport::TestCase
  include Rapport::Importer

  def import(csv, type = "Contact", preview: false, **options)
    file = CsvFile.parse(csv)
    mapping = Mapping.guess(type, file.headers)
    (preview ? Preview.new(file, mapping, user: users(:owner)) : Runner.new(file, mapping, user: users(:owner), **options)).call
  end

  # The preview's report, then the import's, which must agree.
  def preview_and_import(csv, type = "Contact")
    preview = import(csv, type, preview: true)
    report = import(csv, type)
    assert_equal preview.results.map { |r| [ r.line, r.action, r.messages, r.matched_by ] },
      report.results.map { |r| [ r.line, r.action, r.messages, r.matched_by ] }, "the preview and the import disagree"
    report
  end

  def counts(report) = [ report.created, report.updated, report.unchanged, report.failed ]

  # Contacts

  test "a contact without an external_id is matched by email, whatever its case and spaces" do
    report = preview_and_import("First Name,E-mail,Job Title\nJordan, JORDAN@Northstar.example ,COO\nNew,new@x.example,\n")
    assert_equal [ 1, 1, 0, 0 ], counts(report)
    assert_equal({ "email" => 1 }, report.matches)
    jordan = contacts(:jordan).reload
    assert_equal [ "COO", "cont-jordan", "Ellis" ], [ jordan.title, jordan.external_id, jordan.last_name ]

    assert_equal [ 0, 0, 2, 0 ], counts(preview_and_import("First Name,E-mail,Job Title\nJordan,jordan@northstar.example,COO\nNew,new@x.example,\n"))
  end

  test "an external_id that matches wins over an email that would" do
    report = preview_and_import("external_id,first_name,email\ncont-jordan,Jordan,jordan.ellis@x.example\n")
    assert_equal({ "external_id" => 1 }, report.matches)
    assert_equal "jordan.ellis@x.example", contacts(:jordan).reload.email
  end

  test "an unknown external_id falls back to email; a record keeps its own id, one with none takes the row's" do
    contacts(:maya).update!(external_id: nil)
    csv = "external_id,first_name,email,title\nh-1,Jordan,jordan@northstar.example,COO\nh-2,Maya,maya@harborbooks.example,Head buyer\n"
    assert_equal [ 0, 2, 0, 0 ], counts(preview_and_import(csv))
    assert_equal [ "cont-jordan", "COO" ], contacts(:jordan).reload.values_at(:external_id, :title)
    assert_equal [ "h-2", "Head buyer" ], contacts(:maya).reload.values_at(:external_id, :title)
    assert_equal [ 0, 0, 2, 0 ], counts(preview_and_import(csv))
  end

  test "Google and HubSpot exports update what is here, twice over" do
    google = "First Name,Last Name,Organization Name,E-mail 1 - Value,Phone 1 - Value\nJordan,Ellis,Northstar Supply,Jordan@northstar.example,555-0999\nAda,Byron,,ada@x.example,555-0998\n"
    assert_equal [ 1, 1, 0, 0 ], counts(preview_and_import(google))
    assert_equal "555-0999", contacts(:jordan).reload.phone
    assert_equal [ 0, 0, 2, 0 ], counts(preview_and_import(google))

    hubspot = "Company name,Company Domain Name,Phone Number\nNorthstar Supply Inc,northstar.example,555-0888\nBrand New,brandnew.example,\n"
    assert_equal [ 1, 1, 0, 0 ], counts(preview_and_import(hubspot, "Company"))
    northstar = companies(:northstar).reload
    assert_equal [ "Northstar Supply Inc", "https://northstar.example", "555-0888" ], northstar.values_at(:name, :website, :phone)
    assert_equal "https://brandnew.example", Company.find_by!(name: "Brand New").website
    assert_equal [ 0, 0, 2, 0 ], counts(preview_and_import(hubspot, "Company"))
  end

  test "a repeat of an earlier row is an error on its line, as a repeated external_id is" do
    report = preview_and_import("first_name,last_name,email\nAda,Byron,ada@x.example\nada,BYRON,ADA@x.example\n")
    assert_equal [ 1, 0, 0, 1 ], counts(report)
    assert_equal [ "line 3: email ADA@x.example is already used on line 2 of this file" ], report.error_lines
  end

  test "two people on one address stay two people, and never overwrite each other" do
    csv = "first_name,last_name,email\nAda,Byron,family@x.example\nMary,Byron,family@x.example\n"
    assert_equal [ 2, 0, 0, 0 ], counts(preview_and_import(csv))
    assert_equal [ 0, 0, 2, 0 ], counts(preview_and_import(csv)), "by name, the next time"

    # One of them already here under another name is updated; the other is added.
    Contact.where(first_name: "Mary").destroy_all
    assert_equal [ 1, 0, 1, 0 ], counts(preview_and_import(csv))
    assert_equal %w[Ada Mary], Contact.where(email: "family@x.example").order(:first_name).pluck(:first_name)
  end

  test "rows that each have their own external_id are never merged" do
    csv = "external_id,first_name,email\nx-1,Ada,ada@x.example\nx-2,Ada,ada@x.example\n"
    assert_equal [ 2, 0, 0, 0 ], counts(preview_and_import(csv))
    # x-9 may not take Jordan: a later row names Jordan by external_id.
    csv = "external_id,first_name,email\nx-9,Other,jordan@northstar.example\ncont-jordan,Jordan,jordan@northstar.example\n"
    report = preview_and_import(csv)
    assert_equal 1, report.created
    assert_equal "Jordan", contacts(:jordan).reload.first_name
  end

  test "an address several contacts share, with no name to tell them apart, is an error that says what to do" do
    Contact.create!(first_name: "Jo", email: "jordan@northstar.example")
    report = preview_and_import("first_name,email\nPat,jordan@northstar.example\n")
    assert_equal [ "line 2: 2 contacts have the email jordan@northstar.example; add an External ID to say which" ], report.error_lines
    assert_equal 1, import("first_name,last_name,email,title\nJordan,Ellis,jordan@northstar.example,COO\n").updated
  end

  test "an active contact is matched before an archived one" do
    active = Contact.create!(first_name: "Devon", email: "devon@cedarmill.example")
    import("first_name,email,title\nDevon,devon@cedarmill.example,CEO\n")
    assert_equal [ "CEO", "Director" ], [ active.reload.title, contacts(:archived_contact).reload.title ]
  end

  test "a blank email matches nobody" do
    Contact.create!(first_name: "Quiet")
    assert_equal 1, preview_and_import("first_name,email\nQuiet,\n").created
  end

  # Companies

  test "a company is matched by its website's domain, however the address is written" do
    %w[https://northstar.example http://www.NORTHSTAR.example/about?x=1 northstar.example www.northstar.example/contact https://northstar.example:443/].each do |site|
      report = import("name,website,phone\nNorthstar Supply,#{site},555-#{rand(1000..9999)}\n", "Company", preview: true)
      assert_equal({ "website" => 1 }, report.matches, site)
    end
    import("name,website\nNorthstar Supply,northstar.example\n", "Company")
    assert_equal "https://northstar.example", companies(:northstar).reload.website, "a bare domain does not replace a full address"
  end

  test "without a website match, a company is matched by its exact name, whatever its case and spaces" do
    report = preview_and_import("name,phone\n\"  harbor   BOOKS \",555-0777\nHarbor,555-0778\n", "Company")
    assert_equal [ 1, 1, 0, 0 ], counts(report)
    assert_equal({ "name" => 1 }, report.matches)
    assert_equal "555-0777", companies(:harbor).reload.phone
  end

  test "companies on a site businesses share are not one company" do
    Company.create!(name: "Alder Cafe", website: "https://www.facebook.com/aldercafe")
    report = preview_and_import("name,website\nBirch Cafe,https://facebook.com/birchcafe\n", "Company")
    assert_equal 1, report.created
  end

  test "one name on two websites in a file is two companies; on one, or none, it is a repeat" do
    csv = "name,website\nAcme,https://acme-east.example\nAcme,https://acme-west.example\n"
    assert_equal [ 2, 0, 0, 0 ], counts(preview_and_import(csv, "Company"))
    assert_equal [ 0, 0, 2, 0 ], counts(preview_and_import(csv, "Company"))
    report = preview_and_import("name,website\nZed,\nzed,https://zed.example\n", "Company")
    assert_equal [ "line 3: name zed is already used on line 2 of this file" ], report.error_lines
  end

  test "a contact row still links its company" do
    import("first_name,email,company\nJordan,jordan@northstar.example,Harbor Books\n")
    assert_equal companies(:harbor), contacts(:jordan).reload.company
  end

  # The rest

  test "deals match by external_id only" do
    assert_equal 1, preview_and_import("name,contact_email\nNorthstar renewal,jordan@northstar.example\n", "Deal").created
  end

  test "sample data never touches a member's own record that shares a name or email" do
    mine = Company.create!(name: "Birch Creek Coffee", phone: "555-0000")
    me = Contact.create!(first_name: "Clara", email: "clara@alderpine.example", title: "Mine")
    assert Rapport::Packs::Installer.install(Rails.root.join("packs/general"), sample: true, force: true, owner: users(:owner)).success?
    assert_equal [ "555-0000", nil ], mine.reload.values_at(:phone, :external_id)
    assert_equal [ "Mine", nil ], me.reload.values_at(:title, :external_id)
  end

  test "the mapping says in words what will match" do
    words = ->(type, *headers) { Mapping.guess(type, headers).match_summary }
    assert_equal "Rows match existing contacts by External ID, then by email; a match is updated and the rest are created.", words.("Contact", "External ID", "Email")
    assert_equal "Rows match existing companies by website domain, then by name; a match is updated and the rest are created.", words.("Company", "Name", "Website")
    assert_equal "No column can match existing contacts, so every row creates a new contact.", words.("Contact", "First name")
    assert_equal "No column can match existing deals, so every row creates a new deal.", words.("Deal", "Name")
  end

  test "matching does not slow with the size of the file" do
    csv = +"first_name,email\n"
    3_000.times { |i| csv << "Bulk#{i},bulk#{i}@x.example\n" }
    import(csv)
    queries = 0
    counter = ->(*, payload) { queries += 1 if payload[:sql].start_with?('SELECT "contacts"') }
    report = ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { import(csv, preview: true) }
    assert_equal [ 0, 0, 3_000, 0 ], counts(report)
    assert_operator queries, :<=, 30, "#{queries} queries for 3,000 rows"
  end
end
