require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

class RapportCliMergeTest < ActiveSupport::TestCase
  def run_cli(argv)
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new("")).run(argv)
    [ out.string, err.string, code ]
  end

  setup do
    @duplicate = Contact.create!(first_name: "Jordan", last_name: "Ellis", email: "jellis@other.example", tag_list: "fair")
    @deal = Deal.create!(name: "Fair order", contact: @duplicate, owner: users(:owner), pipeline: pipelines(:default), stage: stages(:lead))
  end

  test "a dry run shows the plan and changes nothing" do
    out, err, code = run_cli(%W[contacts merge #{@duplicate.id} --into 201 --dry-run --as owner@example.com --json])
    assert_equal Rapport::CLI::OK, code, err
    plan = JSON.parse(out)
    assert plan["dry_run"]
    assert_equal 1, plan.dig("moved", "deals")
    assert_equal [ "fair" ], plan["tags_added"]
    assert_includes plan["fields"], { "field" => "email", "kept" => "jordan@northstar.example", "merged" => "jellis@other.example", "outcome" => "note" }
    assert Contact.exists?(@duplicate.id)
  end

  test "merges, acting as a member, and refuses bad requests" do
    out, err, code = run_cli(%W[contacts merge #{@duplicate.id} --into 201 --as member@example.com])
    assert_equal Rapport::CLI::OK, code, err
    assert_match(/\AMerged ##{@duplicate.id} Jordan Ellis into #201/, out)
    assert_not Contact.exists?(@duplicate.id)
    assert_equal 201, @deal.reload.contact_id
    assert_equal users(:member), DomainEvent.where(event_type: "contact.merged").last.actor
    entry = Contact.find(201).activities.where(system_entry: true).first
    assert_equal users(:member), entry.user
    assert_includes entry.body, "Merged Jordan Ellis (contact ##{@duplicate.id})"

    _out, err, code = run_cli(%w[contacts merge 201 --into 201 --as owner@example.com])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/cannot be merged into itself/, err)

    _out, err, code = run_cli(%w[contacts merge 202])
    assert_equal Rapport::CLI::USAGE, code
    assert_match(/--into is required/, err)

    _out, err, code = run_cli(%w[contacts merge 202 --into 201])
    assert_equal Rapport::CLI::USAGE, code
    assert_match(/Acting user required/, err)

    _out, _err, code = run_cli(%w[companies merge 102 --into 999999 --as owner@example.com])
    assert_equal Rapport::CLI::NOT_FOUND, code

    _out, err, code = run_cli(%W[contacts show #{@duplicate.id}])
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match(/merged into contact #201/, err)
  end
end
