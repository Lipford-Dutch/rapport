require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

class RapportCliEraseTest < ActiveSupport::TestCase
  def run_cli(argv, env: {})
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new(""), env: env).run(argv)
    [ out.string, err.string, code ]
  end

  setup do
    @contact = Contact.create!(first_name: "Taylor", last_name: "Brooks", email: "taylor@example.com")
    @company = Company.create!(name: "Birch & Stone")
    @deal = Deal.create!(
      name: "Birch Remodel", contact: @contact, company: @company,
      owner: users(:owner), pipeline: pipelines(:default), stage: stages(:lead)
    )
  end

  test "owner can erase contact, company, and deal locally with typed confirmation" do
    out, err, code = run_cli(%W[contacts erase #{@contact.id} --confirm DELETE\ Taylor\ Brooks --as owner@example.com --json])
    assert_equal Rapport::CLI::OK, code, err
    payload = JSON.parse(out)
    assert payload["erased"]
    assert_equal "Contact", payload["record_type"]
    assert_equal @contact.id, payload["id"]
    assert_equal 1, payload.dig("unlinked", "deals")
    assert_not Contact.exists?(@contact.id)
    assert_nil @deal.reload.contact_id

    out, err, code = run_cli(%W[companies erase #{@company.id} --confirm delete\ birch\ &\ stone --as owner@example.com])
    assert_equal Rapport::CLI::OK, code, err
    assert_match(/Erased Company ##{@company.id}/, out)
    assert_not Company.exists?(@company.id)
    assert_nil @deal.reload.company_id

    out, err, code = run_cli(%W[deals erase #{@deal.id} --confirm DELETE\ Birch\ Remodel --as owner@example.com])
    assert_equal Rapport::CLI::OK, code, err
    assert_match(/Erased Deal ##{@deal.id}/, out)
    assert_not Deal.exists?(@deal.id)
  end

  test "refuses non-owners, wrong confirmation, missing options, remote mode, and unknown IDs" do
    _out, err, code = run_cli(%W[contacts erase #{@contact.id} --confirm DELETE\ Taylor\ Brooks --as member@example.com])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/Only workspace owners/, err)
    assert Contact.exists?(@contact.id)

    _out, err, code = run_cli(%W[contacts erase #{@contact.id} --confirm Wrong --as owner@example.com])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/DELETE Taylor Brooks/, err)
    assert Contact.exists?(@contact.id)

    _out, err, code = run_cli(%W[contacts erase #{@contact.id} --as owner@example.com])
    assert_equal Rapport::CLI::USAGE, code
    assert_match(/--confirm is required/, err)

    _out, err, code = run_cli(%W[contacts erase #{@contact.id} --confirm DELETE\ Taylor\ Brooks])
    assert_equal Rapport::CLI::USAGE, code
    assert_match(/Acting user required/, err)

    _out, err, code = run_cli(
      %W[contacts erase #{@contact.id} --confirm DELETE\ Taylor\ Brooks --as owner@example.com],
      env: { "RAPPORT_URL" => "https://crm.example.com", "RAPPORT_TOKEN" => "rap_dummy" }
    )
    assert_equal Rapport::CLI::USAGE, code
    assert_match(/local data folder/, err)
    assert Contact.exists?(@contact.id)

    _out, _err, code = run_cli(%w[contacts erase 999999 --confirm DELETE\ Nobody --as owner@example.com])
    assert_equal Rapport::CLI::NOT_FOUND, code
  end
end
