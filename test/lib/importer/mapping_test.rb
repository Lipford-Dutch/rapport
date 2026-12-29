require "test_helper"

class Rapport::Importer::MappingTest < ActiveSupport::TestCase
  Mapping = Rapport::Importer::Mapping

  test "guesses core fields from common headers" do
    mapping = Mapping.guess("Contact", [ "First Name", "Surname", "E-mail", "Phone Number", "Job Title", "Company", "ID?", "External ID", "Labels" ])
    assert_equal "first_name", mapping.target_for("First Name")
    assert_equal "last_name", mapping.target_for("Surname")
    assert_equal "email", mapping.target_for("E-mail")
    assert_equal "phone", mapping.target_for("Phone Number")
    assert_equal "title", mapping.target_for("Job Title")
    assert_equal "company", mapping.target_for("Company")
    assert_equal "external_id", mapping.target_for("External ID")
    assert_equal "tags", mapping.target_for("Labels")
    assert_nil mapping.target_for("ID?")
    assert_equal "External ID", mapping.header_for("external_id")
  end

  test "guesses custom fields by key, label and exported header" do
    mapping = Mapping.guess("Contact", [ "Account tier", "priority_score", "custom.renewal_date", "Legacy code" ])
    assert_equal "custom.account_tier", mapping.target_for("Account tier")
    assert_equal "custom.priority_score", mapping.target_for("priority_score")
    assert_equal "custom.renewal_date", mapping.target_for("custom.renewal_date")
    assert_nil mapping.target_for("Legacy code"), "a retired field is not a target"
  end

  test "guesses per record type and never maps two columns to one field" do
    company = Mapping.guess("Company", [ "Company Name", "URL", "Region" ])
    assert_equal "name", company.target_for("Company Name")
    assert_equal "website", company.target_for("URL")
    assert_equal "custom.region", company.target_for("Region")

    deal = Mapping.guess("Deal", [ "Deal name", "Amount", "Stage", "Owner", "Contact", "Email" ])
    assert_equal %w[name value stage owner_email contact_email], deal.columns.values.first(5)
    assert_nil deal.target_for("Email")

    contact = Mapping.guess("Contact", [ "Name", "Email", "Email address" ])
    assert_equal "full_name", contact.target_for("Name")
    assert_equal "email", contact.target_for("Email")
    assert_nil contact.target_for("Email address")
  end

  test "round-trips through the YAML map file" do
    headers = [ "First Name", "Tier", "Junk" ]
    mapping = Mapping.new("Contact", { "First Name" => "first_name", "Tier" => "custom.account_tier", "Junk" => nil })
    loaded = Mapping.from_yaml("Contact", mapping.to_yaml, headers)
    assert_equal mapping.columns, loaded.columns
    assert_equal "skip", loaded.columns["Junk"]
    assert loaded.valid?
  end

  test "reports unknown fields, duplicate targets and missing headers" do
    mapping = Mapping.from_yaml("Contact", "columns:\n  A: first_name\n  B: first_name\n  C: shoe_size\n  Z: email\n", %w[A B C])
    assert_includes mapping.errors, "2 columns map to first_name; map it from one column"
    assert_includes mapping.errors, "column C maps to shoe_size, which is not a contact field"
    assert_includes mapping.errors, "the map names a column the file does not have: Z"
  end

  test "rejects a map file that is not a columns hash or not YAML" do
    assert_raises(ArgumentError) { Mapping.from_yaml("Contact", "- a\n- b\n", []) }
    assert_raises(ArgumentError) { Mapping.from_yaml("Contact", "columns: [\n", []) }
    assert_raises(ArgumentError) { Mapping.from_yaml("Contact", "--- !ruby/object:Object {}\n", []) }
    assert_raises(ArgumentError) { Mapping.new("User", {}) }
  end
end
