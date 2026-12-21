require "test_helper"

class Rapport::Importer::ExportTest < ActiveSupport::TestCase
  Export = Rapport::Importer::Export

  test "prefixes cells a spreadsheet would run as a formula" do
    [ "=SUM(A1)", "+1 555", "-5", "@cmd", "\tx", "\rx" ].each do |value|
      assert_equal "'#{value}", Export.escape(value)
    end
    [ "plain", "a=b", "", 42, -5 ].each { |value| assert_equal value, Export.escape(value) }
    assert_nil Export.escape(nil)
  end

  test "exports in the scope's order with the chosen custom columns" do
    contacts(:maya).update!(notes: "=HYPERLINK(\"http://x\")")
    scope = Contact.active.includes(:company, :tags).sorted_by("name", "desc")
    csv = CSV.parse(Export.new("Contact", scope, custom_fields: [ custom_fields(:contact_tier) ]).to_csv, headers: true)

    assert_equal %w[Patel Ellis], csv.map { |r| r["last_name"] }
    assert_equal "custom.account_tier", csv.headers.last
    assert_equal "'=HYPERLINK(\"http://x\")", csv.first["notes"]
    assert_equal "vip, wholesale", csv[1]["tags"]
    assert_equal "Northstar Supply", csv[1]["company"]
  end

  test "streams in batches past the batch size" do
    Contact.insert_all(Array.new(Export::BATCH_SIZE + 5) { |i| { first_name: "Bulk#{i}", custom_values: {}, created_at: Time.current, updated_at: Time.current } })
    lines = Export.new("Contact", Contact.order(:id)).lines.to_a
    assert_equal Contact.count + 1, lines.size
  end

  test "an exported file imports back onto the same records" do
    csv = Export.new("Contact", Contact.active.includes(:company, :tags).order(:id), custom_fields: CustomField.active_for("Contact")).to_csv
    file = Rapport::Importer::CsvFile.parse(csv)
    report = Rapport::Importer::Runner.new(file, Rapport::Importer::Mapping.guess("Contact", file.headers)).call

    assert report.ok?, report.error_lines.inspect
    assert_equal [ 0, 0, 2 ], [ report.created, report.updated, report.unchanged ]
    assert_equal %w[vip wholesale], contacts(:jordan).reload.tag_names
  end

  test "formula-guarded values like international phone numbers round-trip cleanly" do
    contacts(:jordan).update!(phone: "+1 555 0100", notes: "=SUM(A1)")
    contacts(:maya).update!(phone: "-555-0101", notes: "@handle")

    csv = Export.new("Contact", Contact.active.includes(:company, :tags).order(:id)).to_csv
    assert_includes csv, "'+1 555 0100"
    assert_includes csv, "'=SUM(A1)"

    file = Rapport::Importer::CsvFile.parse(csv)
    report = Rapport::Importer::Runner.new(file, Rapport::Importer::Mapping.guess("Contact", file.headers)).call

    assert report.ok?, report.error_lines.inspect
    assert_equal [ 0, 0, 2 ], [ report.created, report.updated, report.unchanged ]
    assert_equal "+1 555 0100", contacts(:jordan).reload.phone
    assert_equal "=SUM(A1)", contacts(:jordan).notes
    assert_equal "-555-0101", contacts(:maya).reload.phone
    assert_equal "@handle", contacts(:maya).notes
  end
end
