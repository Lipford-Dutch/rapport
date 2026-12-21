require "test_helper"
require "open3"
require "stringio"
require Rails.root.join("lib/rapport/cli")

class RapportCliRecordsTest < ActiveSupport::TestCase
  def run_cli(argv, input: "")
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new(input)).run(argv)
    [ out.string, err.string, code ]
  end

  test "show and activities list match goldens and unknown id exits 3" do
    {
      %w[activities list --json] => "activities_list.json",
      %w[contacts show 201 --json] => "contacts_show.json",
      %w[companies show 101 --json] => "companies_show.json",
      %w[deals show 301 --json] => "deals_show.json",
      %w[tasks show 401 --json] => "tasks_show.json",
      %w[activities show 502 --json] => "activities_show.json"
    }.each do |argv, golden|
      out, err, code = run_cli(argv)
      assert_equal Rapport::CLI::OK, code, "expected 0 for #{argv.join(' ')}, stderr: #{err}"
      assert_empty err
      assert_equal File.read(Rails.root.join("test/golden", golden)), out
    end

    _out, err, code = run_cli(%w[contacts show 999999])
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match(/not found/i, err)
  end

  test "tasks update reschedules, reassigns and relinks a task" do
    out, err, code = run_cli(%w[tasks update 402 --as owner@example.com --set due_on=2026-03-09 --set owner_id=1 --set subject_type=deal --set subject_id=301 --set title=Revised --json])
    assert_equal Rapport::CLI::OK, code, err
    task = JSON.parse(out)
    assert_equal [ "Revised", "2026-03-09", 1, "Deal", 301 ], task.values_at("title", "due_on", "owner_id", "subject_type", "subject_id")

    _out, err, code = run_cli(%w[tasks update 402 --as owner@example.com --set completed_at=2026-01-01])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/use complete_task/, err)
  end

  test "create and update contacts via --set and --json-input with --as and RAPPORT_USER" do
    _out, err, code = run_cli(%w[contacts create --set first_name=MissingActor])
    assert_equal Rapport::CLI::USAGE, code
    assert_match(/Acting user required/, err)

    _out, err, code = run_cli(%w[contacts create --as inactive@example.com --set first_name=Blocked])
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match(/deactivated/, err)

    _out, err, code = run_cli(%w[contacts create --as owner@example.com --set last_name=])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/First name can't be blank/, err)

    out, err, code = run_cli(%w[
      contacts create --as owner@example.com --json
      --set first_name=Taylor --set last_name=Brooks
      --set custom.account_tier=Enterprise --set custom.priority_score=77
      --set tags=vip,outbound
    ])
    assert_equal Rapport::CLI::OK, code, err
    created = JSON.parse(out)
    assert_equal "Taylor", created["first_name"]
    assert_equal({ "account_tier" => "Enterprise", "priority_score" => 77 }, created["custom"])
    assert_equal %w[outbound vip], created["tags"]

    previous_user = ENV["RAPPORT_USER"]
    ENV["RAPPORT_USER"] = "member@example.com"
    begin
      out, err, code = run_cli(
        [ "contacts", "update", created["id"].to_s, "--json-input", "--json" ],
        input: JSON.generate({ title: "VP Sales", tags: [ "vip" ] })
      )
      assert_equal Rapport::CLI::OK, code, err
      updated = JSON.parse(out)
      assert_equal "VP Sales", updated["title"]
      assert_equal [ "vip" ], updated["tags"]
    ensure
      ENV["RAPPORT_USER"] = previous_user
    end
  end

  test "deals move, win, lose and tasks complete work and enforce exit codes" do
    out, err, code = run_cli(%w[deals move 301 --stage proposal --as member@example.com --agent Codex --json])
    assert_equal Rapport::CLI::OK, code, err
    assert_equal "proposal", JSON.parse(out)["stage_key"]
    assert_equal "Codex", Deal.find(301).activities.first.agent_name

    _out, err, code = run_cli([ "deals", "lose", "301", "--reason", "", "--as", "member@example.com" ])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/Lost reason can't be blank/, err)

    out, err, code = run_cli([ "deals", "lose", "301", "--reason", "Went quiet", "--as", "member@example.com", "--json" ])
    assert_equal Rapport::CLI::OK, code, err
    assert_equal "lost", JSON.parse(out)["status"]

    out, err, code = run_cli(%w[deals win 305 --as owner@example.com --json])
    assert_equal Rapport::CLI::OK, code, err
    assert_equal "won", JSON.parse(out)["status"]

    out, err, code = run_cli(%w[tasks complete 401 --as owner@example.com --json])
    assert_equal Rapport::CLI::OK, code, err
    assert_not_nil JSON.parse(out)["completed_at"]
  end

  test "activities create and update attribute user and agent" do
    out, err, code = run_cli([
      "activities", "create", "--as", "member@example.com", "--agent", "Claude", "--json",
      "--set", "subject_type=contact", "--set", "subject_id=201",
      "--set", "kind=note", "--set", "body=Reviewed contract"
    ])
    assert_equal Rapport::CLI::OK, code, err
    activity = JSON.parse(out)
    assert_equal "Claude", activity["agent_name"]
    assert_equal users(:member).id, activity["user_id"]

    out, err, code = run_cli([
      "activities", "update", activity["id"].to_s, "--as", "member@example.com", "--json",
      "--set", "body=Reviewed signed contract"
    ])
    assert_equal Rapport::CLI::OK, code, err
    assert_equal "Reviewed signed contract", JSON.parse(out)["body"]
  end

  test "CLI rejects unknown, non-settable, and retired custom keys with exit 4" do
    assert_no_difference "Contact.count" do
      _out, err, code = run_cli(%w[
        contacts create --as owner@example.com
        --set first_name=Probe --set archived_at=2020-01-01 --set custom.nope_key=v
      ])
      assert_equal Rapport::CLI::INVALID, code
      assert_match(/archived_at/, err)
      assert_match(/nope_key/, err)
    end

    assert_no_difference "Contact.count" do
      _out, err, code = run_cli(
        %w[contacts create --as owner@example.com --json-input],
        input: JSON.generate({ first_name: "Probe", id: 7777, custom: { legacy_code: "old" } })
      )
      assert_equal Rapport::CLI::INVALID, code
      assert_match(/id/, err)
      assert_match(/legacy_code.*retired/i, err)
    end

    _out, err, code = run_cli(%w[deals update 301 --as owner@example.com --set status=won --set stage_id=999])
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/status/, err)
    assert_match(/stage_id/, err)
  end

  test "CLI list supports --view and exits 3 on unknown view" do
    out, err, code = run_cli(%w[deals list --view high_value --json])
    assert_equal Rapport::CLI::OK, code, err
    assert_equal [ 305, 301 ], JSON.parse(out).map { |d| d["id"] }

    _out, err, code = run_cli(%w[deals list --view no_such_view])
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match(/not found/i, err)
  end

  test "deals list --pipeline lists one pipeline, and @me in --view follows --as or says it matches nothing" do
    out, _err, code = run_cli(%w[deals list --pipeline long --json])
    assert_equal Rapport::CLI::OK, code
    assert_equal [ 305 ], JSON.parse(out).map { |d| d["id"] }

    _out, err, code = run_cli(%w[deals list --pipeline nope])
    assert_equal 3, code
    assert_match "Pipeline 'nope' not found", err

    SavedView.create!(shared: true, record_type: "Deal", key: "mine", name: "Mine", filters: [ { "field" => "owner", "op" => "eq", "value" => "@me" } ])
    out, _err, = run_cli([ "deals", "list", "--view", "mine", "--as", users(:member).email_address, "--json" ])
    assert_equal Deal.active.where(owner: users(:member)).order(:id).pluck(:id), JSON.parse(out).map { |d| d["id"] }

    out, err, code = run_cli(%w[deals list --view mine --json])
    assert_equal Rapport::CLI::OK, code
    assert_equal [], JSON.parse(out)
    assert_match "note: @me matches nothing", err
  end

  test "pack install --primary makes the pack's pipeline the main one" do
    out, err, code = run_cli([ "pack", "install", Rails.root.join("packs/auto-dealer").to_s, "--primary" ])
    assert_equal Rapport::CLI::OK, code, err
    assert_match "auto-dealer 1.4.0 installed", out
    assert_equal "road_to_the_sale", Pipeline.current.key
  end

  test "every command prints its own usage for --help and -h on stdout and exits 0" do
    lines = [
      %w[contacts --help], %w[contacts list --help], %w[contacts create -h], %w[companies list --help],
      %w[deals move --help], %w[deals list -h], %w[tasks complete --help], %w[activities list --help],
      %w[backup --help], %w[restore --help], %w[export --help], %w[import --help], %w[search --help],
      %w[user --help], %w[user add --help], %w[mcp --help], %w[pack --help], %w[pack export --help]
    ]
    lines.each do |argv|
      out, err, code = run_cli(argv)
      assert_equal [ Rapport::CLI::OK, "" ], [ code, err ], argv.join(" ")
      assert_match(/\AUsage:\n  bin\/rapport #{argv.first}\b/, out, argv.join(" "))
    end

    _out, err, code = run_cli(%w[contacts])
    assert_equal Rapport::CLI::USAGE, code
    assert_match "bin/rapport contacts", err
  end

  test "-h after another option is that option's value, not a request for help" do
    out, err, code = run_cli([ "deals", "lose", "301", "--reason", "-h", "--as", "member@example.com", "--json" ])
    assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
    assert_equal [ "lost", "-h" ], JSON.parse(out).values_at("status", "lost_reason")
  end

  test "--help after a valueless flag prints usage on stdout and exits 0" do
    out, err, code = run_cli(%w[search --rebuild --help])
    assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
    assert_match(/\AUsage:\n  bin\/rapport search\b/, out)
  end

  test "deals create rejects non-whole pipeline_id and stage_id and names unknown stage_id" do
    [
      [ { name: "D", contact_id: 201, pipeline_id: 1.5 }, /Pipeline 1\.5 not found/ ],
      [ { name: "D", contact_id: 201, pipeline_id: false }, /Pipeline false not found/ ],
      [ { name: "D", contact_id: 201, stage_id: 1.5 }, /Stage 1\.5 not found/ ],
      [ { name: "D", contact_id: 201, stage_id: false }, /Stage false not found/ ],
      [ { name: "D", contact_id: 201, stage_id: 99_999 }, /Stage 99999 not found/ ]
    ].each do |payload, expected|
      _out, err, code = run_cli(%w[deals create --as owner@example.com --json-input], input: JSON.generate(payload))
      assert_equal Rapport::CLI::INVALID, code, payload.inspect
      assert_match expected, err
    end
  end

  test "json-input refuses 1e400 on deal value and number custom fields without clearing stored value" do
    _out, err, code = run_cli(%w[deals update 301 --as owner@example.com --json-input], input: '{"value": 1e400}')
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/Value/, err)

    _out, err, code = run_cli(%w[contacts update 201 --as owner@example.com --json-input], input: '{"custom": {"priority_score": 1e400}}')
    assert_equal Rapport::CLI::INVALID, code
    assert_match(/must be a number/, err)
    assert_equal 80, Contact.find(201).custom_value(:priority_score)
  end

  test "record commands print one sentence without a NameError backtrace when Rails fails to boot" do
    Dir.mktmpdir do |dir|
      out, err, status = Open3.capture3(
        { "RAILS_ENV" => "production", "RAPPORT_DATA" => dir, "SECRET_KEY_BASE" => "" },
        "bin/rapport", "contacts", "list",
        chdir: Rails.root.to_s
      )
      assert_not status.success?
      assert_empty out
      lines = err.lines.reject { |l| l.include?("VIPS-WARNING") }.map(&:strip).reject(&:empty?)
      assert_equal 1, lines.size, err
      assert_match(/SECRET_KEY_BASE is not set/, lines.first)
      assert_no_match(/NameError/, err)
    end
  end

  test "commands needing the database refuse an unprepared data folder without creating a database file" do
    Dir.mktmpdir do |dir|
      [ %w[contacts list], %w[search hello], %w[user list] ].each do |argv|
        _out, err, status = Open3.capture3(
          { "RAILS_ENV" => "test", "RAPPORT_DATA" => dir },
          "bin/rapport", *argv,
          chdir: Rails.root.to_s
        )
        assert_not status.success?, argv.join(" ")
        lines = err.lines.reject { |l| l.include?("VIPS-WARNING") }.map(&:strip).reject(&:empty?)
        assert_equal 1, lines.size, "#{argv.join(' ')}: #{err}"
        assert_match(/no database at .*db:prepare.*restore/, lines.first)
        assert_empty Dir.children(dir), "#{argv.join(' ')} left files behind: #{Dir.children(dir).inspect}"
      end
    end
  end

  test "a database file that cannot be opened is not reported as missing" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "test.sqlite3"), "NOT A SQLITE DB")
      _out, err, status = Open3.capture3({ "RAILS_ENV" => "test", "RAPPORT_DATA" => dir }, "bin/rapport", "contacts", "list", chdir: Rails.root.to_s)
      assert_not status.success?
      lines = err.lines.reject { |l| l.include?("VIPS-WARNING") }.map(&:strip).reject(&:empty?)
      assert_equal 1, lines.size, err
      assert_match(/\Arapport: the database at .*test\.sqlite3 cannot be opened \(.+\); check the folder's permissions/, lines.first)
      assert_equal "NOT A SQLITE DB", File.read(File.join(dir, "test.sqlite3"))
    end
  end

  test "private views require their creator as the acting member" do
    view = SavedView.create!(record_type: "Contact", name: "Personal leads", created_by: users(:member))
    assert_no_match view.name, run_cli(%w[views list]).first
    assert_equal Rapport::CLI::NOT_FOUND, run_cli([ "views", "show", view.key ]).last
    assert_equal Rapport::CLI::NOT_FOUND, run_cli(%W[contacts list --view #{view.key} --as owner@example.com]).last
    assert_equal Rapport::CLI::OK, run_cli(%W[contacts list --view #{view.key} --as member@example.com]).last
  end

  test "CLI tasks create, update and list carry due_time and notes" do
    out, err, code = run_cli([
      "tasks", "create", "--as", "owner@example.com", "--json",
      "--set", "title=Call supplier", "--set", "due_on=2026-03-20",
      "--set", "due_time=10:15", "--set", "notes=Ask for lead time"
    ])
    assert_equal Rapport::CLI::OK, code, err
    task = JSON.parse(out)
    assert_equal "10:15", task["due_time"]
    assert_equal "Ask for lead time", task["notes"]

    out, err, code = run_cli([
      "tasks", "update", task["id"].to_s, "--as", "owner@example.com", "--json",
      "--set", "due_time=16:00", "--set", "notes=Updated note"
    ])
    assert_equal Rapport::CLI::OK, code, err
    updated = JSON.parse(out)
    assert_equal "16:00", updated["due_time"]
    assert_equal "Updated note", updated["notes"]

    list_out, err, code = run_cli(%w[tasks list])
    assert_equal Rapport::CLI::OK, code, err
    assert_includes list_out, "2026-03-20 16:00"
  end
end
