require "test_helper"
require "stringio"
require "tmpdir"
require Rails.root.join("lib/rapport/cli")

# The new custom field types through saved views, CSV, the CLI, the records
# layer behind MCP, the MCP schema, and packs.
class CustomFieldTypesIntegrationTest < ActiveSupport::TestCase
  include Rapport::Importer

  setup do
    @interests = CustomField.create!(record_type: "Contact", key: "interests", label: "Interests",
      field_type: "multi_select", options: [ "Email", "Phone", "Text, SMS" ])
    @opted_in = CustomField.create!(record_type: "Contact", key: "opted_in", label: "Opted in", field_type: "checkbox")
    @budget = CustomField.create!(record_type: "Contact", key: "budget", label: "Budget", field_type: "currency")
    @site = CustomField.create!(record_type: "Contact", key: "homepage", label: "Homepage", field_type: "url")
  end

  def filtered(*filters)
    Rapport::Views::Query.new(record_type: "Contact", base_scope: Contact.where(first_name: %w[Both Mail None]),
      filters: filters.map { |field, op, value| { "field" => field, "op" => op, "value" => value } }).relation.to_a
  end

  test "saved view filters on a multi_select and a checkbox" do
    both = Contact.create!(first_name: "Both", custom_fields: { interests: [ "Email", "Text, SMS" ], opted_in: "yes" })
    mail = Contact.create!(first_name: "Mail", custom_fields: { interests: [ "Email" ], opted_in: "no" })
    none = Contact.create!(first_name: "None")

    assert_equal [ both, mail ].sort, filtered([ "custom.interests", "eq", "email" ]).sort
    assert_equal [ both ], filtered([ "custom.interests", "eq", "Text, SMS" ])
    assert_equal [ mail, none ].sort, filtered([ "custom.interests", "not_eq", "Text, SMS" ]).sort
    assert_equal [ both ], filtered([ "custom.interests", "contains", "sms" ])
    assert_equal [ none ], filtered([ "custom.interests", "is_empty", nil ])
    assert_equal [ both, mail ].sort, filtered([ "custom.interests", "is_present", nil ]).sort
    assert_empty filtered([ "custom.interests", "gt", "a" ])

    assert_equal [ both ], filtered([ "custom.opted_in", "eq", "true" ])
    assert_equal [ mail ], filtered([ "custom.opted_in", "eq", "No" ])
    assert_equal [ mail, none ].sort, filtered([ "custom.opted_in", "not_eq", "yes" ]).sort
  end

  test "CSV export joins multi_select choices and import reads them back" do
    Contact.create!(first_name: "Both", external_id: "mx-1",
      custom_fields: { interests: [ "Email", "Text, SMS" ], opted_in: true, budget: "1250.5", homepage: "https://a.example" })
    scope = Contact.where(external_id: "mx-1")
    csv = CSV.parse(Export.new("Contact", scope, custom_fields: [ @interests, @opted_in, @budget, @site ]).to_csv, headers: true)
    row = csv.first
    assert_equal "Email; Text, SMS", row["custom.interests"]
    assert_equal "true", row["custom.opted_in"]
    assert_equal "1250.5", row["custom.budget"]

    Contact.where(external_id: "mx-1").update_all(custom_values: {})
    file = CsvFile.parse(csv.to_csv)
    report = Runner.new(file, Mapping.guess("Contact", file.headers), user: users(:owner)).call
    assert report.ok?, report.error_lines.inspect
    assert_equal({ "interests" => [ "Email", "Text, SMS" ], "opted_in" => "true", "budget" => 1250.5, "homepage" => "https://a.example" },
      Contact.find_by!(external_id: "mx-1").custom_values)
  end

  test "import reports a bad value for a new type on its line" do
    file = CsvFile.parse("first_name,custom.opted_in,custom.homepage\nAl,maybe,javascript:alert(1)\n")
    report = Runner.new(file, Mapping.guess("Contact", file.headers), user: users(:owner)).call
    assert_not report.ok?
    message = report.error_lines.inspect
    assert_match "must be yes or no", message
    assert_match "must be a web address", message
  end

  test "the CLI sets a multi_select and a checkbox with --set" do
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new).run(
      %w[contacts create --as owner@example.com --json --set first_name=Cli --set custom.interests=email,phone --set custom.opted_in=yes --set custom.budget=$2,500])
    assert_equal Rapport::CLI::OK, code, err.string
    created = JSON.parse(out.string)
    assert_equal({ "interests" => [ "Email", "Phone" ], "opted_in" => "true", "budget" => 2500 }, created["custom"])
  end

  test "the records layer takes MCP-style JSON values and refuses bad ones" do
    contact = Rapport::Records.create("contacts",
      { first_name: "Agent", custom: { interests: [ "Phone" ], opted_in: false, budget: 10.5 } }, actor: users(:owner).email_address)
    assert_equal({ "interests" => [ "Phone" ], "opted_in" => "false", "budget" => 10.5 }, contact[:custom])

    error = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.create("contacts", { first_name: "Agent", custom: { interests: [ "Fax" ] } }, actor: users(:owner).email_address)
    end
    assert_match "includes Fax, which is not in the list", error.message
  end

  test "the MCP schema types each new field" do
    CustomField.create!(record_type: "Contact", key: "billing_email", label: "Billing email", field_type: "email")
    props = Rapport::Mcp::SchemaBuilder.custom_fields_schema[:properties]
    assert_equal({ type: "array", items: { type: "string", enum: [ "Email", "Phone", "Text, SMS" ] }, uniqueItems: true },
      props["interests"].except(:description))
    assert_equal "boolean", props["opted_in"][:type]
    assert_equal "number", props["budget"][:type]
    assert_equal "uri", props["homepage"][:format]
    assert_equal "email", props["billing_email"][:format]
    assert_match "multi-select", props["interests"][:description]
    assert_match "interests (Interests, multi_select, options: Email|Phone|Text, SMS)", Rapport::Mcp::SchemaBuilder.custom_fields_summary
  end

  test "a pack installs and exports multi_select options and stage probabilities" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), { "name" => "typed", "version" => "1.0.0", "description" => "Typed fields", "format" => 1 }.to_yaml)
      File.write(File.join(dir, "pipelines.yml"), [
        { "key" => "typed", "name" => "Typed", "stages" => [
          { "key" => "new", "name" => "New", "probability" => 10 },
          { "key" => "late", "name" => "Late", "probability" => 80 },
          { "key" => "open", "name" => "Open" }
        ] }
      ].to_yaml)
      File.write(File.join(dir, "fields.yml"), {
        "deal" => [
          { "key" => "channels", "label" => "Channels", "type" => "multi_select", "options" => %w[Web Phone] },
          { "key" => "paid", "label" => "Paid", "type" => "checkbox" },
          { "key" => "deposit", "label" => "Deposit", "type" => "currency" }
        ]
      }.to_yaml)

      result = Rapport::Packs::Installer.install(dir)
      assert result.success?, result.errors.join("\n")
      assert_equal %w[Web Phone], CustomField.find_by!(record_type: "Deal", key: "channels").options
      assert_equal "currency", CustomField.find_by!(record_type: "Deal", key: "deposit").field_type
      stages = Pipeline.find_by!(key: "typed").stages
      assert_equal [ 10, 80, nil ], stages.map(&:probability)

      # An owner's probability survives a reinstall that leaves it out.
      stages.last.update!(probability: 50)
      assert Rapport::Packs::Installer.install(dir, force: true).success?
      assert_equal [ 10, 80, 50 ], Pipeline.find_by!(key: "typed").stages.map(&:probability)

      Dir.mktmpdir do |out|
        assert Rapport::Packs::Exporter.export(out).success?
        pipeline = YAML.load_file(File.join(out, "pipelines.yml")).find { |p| p["key"] == "typed" }
        assert_equal [ 10, 80, 50 ], pipeline["stages"].map { |s| s["probability"] }
        fields = YAML.load_file(File.join(out, "fields.yml"))["deal"]
        assert_equal %w[Web Phone], fields.find { |f| f["key"] == "channels" }["options"]
        assert_nil fields.find { |f| f["key"] == "paid" }["options"]
      end
    end
  end

  test "the pack validator checks probabilities and multi_select options" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "pack.yml"), { "name" => "bad", "version" => "1.0.0", "description" => "Bad", "format" => 1 }.to_yaml)
      File.write(File.join(dir, "pipelines.yml"), [
        { "key" => "bad", "name" => "Bad", "stages" => [
          { "key" => "a", "name" => "A", "probability" => 120 },
          { "key" => "b", "name" => "B", "probability" => "half" }
        ] }
      ].to_yaml)
      File.write(File.join(dir, "fields.yml"), {
        "deal" => [
          { "key" => "channels", "label" => "Channels", "type" => "multi_select" },
          { "key" => "paid", "label" => "Paid", "type" => "checkbox", "options" => [ "x" ] }
        ]
      }.to_yaml)
      errors = Rapport::Packs::Validator.validate(Rapport::Packs::Loader.load(dir))
      assert_includes errors, "pipelines.yml: [0].stages[0].probability: must be a whole number from 0 to 100"
      assert_includes errors, "pipelines.yml: [0].stages[1].probability: must be a whole number from 0 to 100"
      assert_includes errors, "fields.yml: deal[0].options: must be a non-empty list of strings for multi_select fields"
      assert_includes errors, "fields.yml: deal[1].options: is only allowed when type is select or multi_select"
    end
  end
end
