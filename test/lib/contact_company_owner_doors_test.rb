require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

# The owner of a contact or company through every door but the web form:
# Records (the CLI and both MCP transports call it), the CLI, MCP, CSV import
# and export, merge and inbound leads. None of them sets an owner unless given.
class ContactCompanyOwnerDoorsTest < ActiveSupport::TestCase
  include Rapport::Importer

  def run_cli(argv)
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new("")).run(argv)
    [ out.string, err.string, code ]
  end

  test "Records leaves the owner empty unless given, and refuses a deactivated member" do
    %w[contact company].each do |type|
      base = type == "contact" ? { "first_name" => "Ada" } : { "name" => "Ada Works" }
      created = Rapport::Records.create(type, base, actor: users(:owner))
      assert_nil created[:owner_id]

      given = Rapport::Records.create(type, base.merge("owner_id" => users(:member).id), actor: users(:owner))
      assert_equal users(:member).id, given[:owner_id]

      updated = Rapport::Records.update(type, given[:id], { "owner_id" => nil }, actor: users(:owner))
      assert_nil updated[:owner_id]

      error = assert_raises(Rapport::Records::ValidationError) do
        Rapport::Records.update(type, given[:id], { "owner_id" => users(:deactivated_member).id }, actor: users(:owner))
      end
      assert_includes error.messages.join, "Owner is deactivated"
    end
  end

  test "the CLI sets and clears an owner with --set owner_id=" do
    out, err, code = run_cli(%W[contacts create --set first_name=Ada --set owner_id=#{users(:member).id} --as owner@example.com --json])
    assert_equal Rapport::CLI::OK, code, err
    contact = JSON.parse(out)
    assert_equal users(:member).id, contact["owner_id"]

    out, err, code = run_cli(%W[contacts update #{contact['id']} --set owner_id= --as owner@example.com --json])
    assert_equal Rapport::CLI::OK, code, err
    assert_nil JSON.parse(out)["owner_id"]

    _out, err, code = run_cli(%W[companies create --set name=Ada\ Works --set owner_id=#{users(:deactivated_member).id} --as owner@example.com])
    assert_equal Rapport::CLI::INVALID, code
    assert_match "Owner is deactivated", err
  end

  test "MCP create_record takes an owner_id and describe_fields lists who may own" do
    tools = Rapport::Mcp::Server.build(actor: users(:owner)).tools
    assert_match "owner_id", JSON.generate(tools["create_record"].to_h)

    res = tools["create_record"].call(type: "company", fields: { name: "Ada Works", owner_id: users(:member).id })
    assert_not res.error?, res.content.inspect
    assert_equal users(:member).id, JSON.parse(res.content.first[:text])["owner_id"]

    res = tools["create_record"].call(type: "contact", fields: { first_name: "Ada" })
    assert_nil JSON.parse(res.content.first[:text])["owner_id"]

    members = JSON.parse(tools["describe_fields"].call.content.first[:text])["members"]
    assert_includes members, { "id" => users(:member).id, "name" => users(:member).name }
    assert_not members.any? { |m| m["id"] == users(:deactivated_member).id }
  end

  test "CSV import links an owner by email, export writes it back, and a file without one leaves it empty" do
    csv = "first_name,email,owner_email\nAda,ada@example.org,MEMBER@example.com\nBo,bo@example.org,\n"
    file = CsvFile.parse(csv)
    report = Runner.new(file, Mapping.guess("Contact", file.headers), user: users(:owner)).call
    assert report.ok?, report.error_lines.inspect
    assert_equal users(:member), Contact.find_by!(email: "ada@example.org").owner
    assert_nil Contact.find_by!(email: "bo@example.org").owner

    exported = CSV.parse(Export.new("Contact", Contact.where(email: %w[ada@example.org bo@example.org]).order(:id)).to_csv, headers: true)
    assert_equal [ "member@example.com", nil ], exported.map { |row| row["owner_email"] }

    file = CsvFile.parse("name,owner\nAda Works,nobody@example.com\n")
    report = Runner.new(file, Mapping.guess("Company", file.headers), user: users(:owner)).call
    assert_not report.ok?
    assert_match "no member has email nobody@example.com", report.error_lines.join
  end

  test "merge keeps the survivor's owner, notes the other's, and fills a blank one" do
    survivor = Contact.create!(first_name: "Ada", owner: users(:owner))
    duplicate = Contact.create!(first_name: "Ada", owner: users(:member))
    result = RecordMerge.new(survivor: survivor, duplicate: duplicate, by: users(:owner)).perform!
    assert_equal users(:owner), survivor.reload.owner
    assert_includes result.merged_notes, "Owner: #{users(:member).name}"

    survivor = Company.create!(name: "Ada Works")
    duplicate = Company.create!(name: "Ada Works Inc", owner: users(:member))
    RecordMerge.new(survivor: survivor, duplicate: duplicate, by: users(:owner)).perform!
    assert_equal users(:member), survivor.reload.owner

    survivor = Company.create!(name: "Bo Works")
    duplicate = Company.create!(name: "Bo Works Inc", owner: users(:member))
    users(:member).update_columns(deactivated_at: Time.current)
    result = RecordMerge.new(survivor: survivor, duplicate: duplicate, by: users(:owner)).perform!
    assert_nil survivor.reload.owner
    assert_includes result.merged_notes, "Owner: #{users(:member).name}"
  end

  test "an inbound lead takes the webhook's chosen default owner, and fills only a blank one on a match" do
    payload = { name: "Grace Hopper", email: "grace@example.com", company: { name: "Compiler Works" } }
    plain = InboundWebhook.create!(name: "No owner")
    result = Rapport::Webhooks::InboundProcessor.new(plain, payload).call
    assert_nil Contact.find(result.contact_id).owner, "the workspace owner is not chosen for contacts"
    assert_nil Company.find(result.company_id).owner
    Contact.find(result.contact_id).destroy!
    Company.find(result.company_id).destroy!

    hook = InboundWebhook.create!(name: "Web", default_owner: users(:member), on_existing_contact: "blanks")
    result = Rapport::Webhooks::InboundProcessor.new(hook, payload).call
    assert_equal users(:member), Contact.find(result.contact_id).owner
    assert_equal users(:member), Company.find(result.company_id).owner

    owned = Contact.create!(first_name: "Linus", email: "linus@example.com", owner: users(:owner))
    unowned = Contact.create!(first_name: "Ken", email: "ken@example.com")
    Rapport::Webhooks::InboundProcessor.new(hook, { email: "linus@example.com" }).call
    Rapport::Webhooks::InboundProcessor.new(hook, { email: "ken@example.com" }).call
    assert_equal users(:owner), owned.reload.owner
    assert_equal users(:member), unowned.reload.owner

    never = InboundWebhook.create!(name: "Never", default_owner: users(:member), on_existing_contact: "never")
    other = Contact.create!(first_name: "Barbara", email: "barbara@example.com")
    Rapport::Webhooks::InboundProcessor.new(never, { email: "barbara@example.com" }).call
    assert_nil other.reload.owner
  end

  test "erasing an owned contact leaves its owner alone and the erased event names no owner" do
    contact = Contact.create!(first_name: "Ada", owner: users(:member))
    RecordErase.new(record: contact, by: users(:owner)).perform!(confirmation: "DELETE Ada")
    assert_not Contact.exists?(contact.id)
    assert users(:member).reload.active?
    payload = DomainEvent.where(event_type: "contact.erased", subject_id: contact.id).last.payload
    assert_not payload.key?("owner_id")
  end
end
