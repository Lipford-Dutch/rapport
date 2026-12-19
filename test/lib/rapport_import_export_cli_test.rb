require "test_helper"
require "stringio"
require Rails.root.join("lib/rapport/cli")

class RapportImportExportCliTest < ActiveSupport::TestCase
  def run_cli(*argv)
    out = StringIO.new
    err = StringIO.new
    code = Rapport::CLI.new(out: out, err: err, input: StringIO.new).run(argv)
    [ out.string, err.string, code ]
  end

  def fixture_path(name)
    file_fixture(name).to_s
  end

  test "import --dry-run prints the mapping and counts and writes nothing" do
    out, err, code = nil
    assert_no_difference -> { Contact.count } do
      out, err, code = run_cli("import", "contacts", fixture_path("contacts.csv"), "--dry-run")
    end
    assert_equal Rapport::CLI::OK, code
    assert_empty err
    assert_match "Account tier -> custom.account_tier", out
    assert_match "Dry run: 3 to create, 1 to update, 0 unchanged, 0 with errors.", out
  end

  test "import twice creates no duplicates" do
    out, _err, code = run_cli("import", "contacts", fixture_path("contacts.csv"))
    assert_equal [ Rapport::CLI::OK, "Imported: 3 created, 1 updated, 0 unchanged, 0 failed.\n" ], [ code, out ]
    count = Contact.count

    out, _err, _code = run_cli("import", "contacts", fixture_path("contacts.csv"))
    assert_equal "Imported: 0 created, 0 updated, 4 unchanged, 0 failed.\n", out
    assert_equal count, Contact.count
  end

  test "bad rows exit 4 with line numbers on stderr and keep the good rows" do
    out, err, code = run_cli("import", "contacts", fixture_path("contacts_bad.csv"))
    assert_equal Rapport::CLI::INVALID, code
    assert_match "Imported: 1 created, 0 updated, 0 unchanged, 5 failed.", out
    assert_match(/^line 3: First name can't be blank$/, err)
    assert_match(/^line 6: external_id cont-2001 is already used on line 2/, err)
    assert Contact.exists?(external_id: "cont-2001")
  end

  test "a --map file overrides the guessed mapping" do
    Dir.mktmpdir do |dir|
      map = File.join(dir, "map.yml")
      File.write(map, "columns:\n  External ID: external_id\n  First name: first_name\n  Title: notes\n")
      _out, err, code = run_cli("import", "contacts", fixture_path("contacts.csv"), "--map", map)
      assert_equal Rapport::CLI::OK, code, err
      riley = Contact.find_by!(external_id: "cont-1001")
      assert_equal [ "Founder", nil, nil ], [ riley.notes, riley.title, riley.last_name ]

      File.write(map, "columns:\n  First name: shoe_size\n")
      _out, err, code = run_cli("import", "contacts", fixture_path("contacts.csv"), "--map", map)
      assert_equal Rapport::CLI::INVALID, code
      assert_match "maps to shoe_size", err
    end
  end

  test "missing files exit 3, usage errors exit 2, unreadable CSV exits 4" do
    assert_equal 3, run_cli("import", "contacts", "/nonexistent.csv").last
    assert_equal 3, run_cli("import", "contacts", fixture_path("contacts.csv"), "--map", "/nonexistent.yml").last
    assert_equal 2, run_cli("import", "widgets", fixture_path("contacts.csv")).last
    assert_equal 2, run_cli("import").last

    Dir.mktmpdir do |dir|
      path = File.join(dir, "latin1.csv")
      File.binwrite(path, "Name\nJos\xE9\n".b)
      _out, err, code = run_cli("import", "contacts", path)
      assert_equal [ 4, true ], [ code, err.include?("not UTF-8") ]
    end
  end

  test "export writes CSV by default and JSON on request" do
    out, _err, code = run_cli("export", "contacts")
    assert_equal Rapport::CLI::OK, code
    rows = CSV.parse(out, headers: true)
    assert_equal %w[201 202], rows.map { |r| r["id"] }
    assert_includes rows.headers, "custom.account_tier"

    out, = run_cli("export", "deals", "--json")
    assert_equal Deal.active.order(:id).pluck(:id), JSON.parse(out).map { |d| d["id"] }

    out, = run_cli("export", "contacts", "--all")
    assert_equal 3, CSV.parse(out, headers: true).size
    assert_equal 2, run_cli("export", "widgets").last
  end

  test "export --view exports a saved view's filters, sort and columns" do
    contacts(:maya).update_columns(email: nil)
    out, err, code = run_cli("export", "contacts", "--view", "with_email")
    assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
    assert_equal %w[201], CSV.parse(out, headers: true).map { |r| r["id"] }

    deals(:renewal).update_columns(value: 9000)
    view = saved_views(:high_value_deals)
    view.update!(columns: view.column_list + [ "custom:deal_priority" ])
    out, = run_cli("export", "deals", "--view", "high_value")
    rows = CSV.parse(out, headers: true)
    expected = Deal.active.open.where("value > 4000").order(value: :desc).pluck(:id).map(&:to_s)
    assert_equal expected, rows.map { |r| r["id"] }
    assert_equal "custom.deal_priority", rows.headers.last

    out, = run_cli("export", "deals", "--view", "high_value", "--json")
    assert_equal expected.map(&:to_i), JSON.parse(out).map { |d| d["id"] }

    _out, err, code = run_cli("export", "contacts", "--view", "nope")
    assert_equal [ Rapport::CLI::NOT_FOUND, "rapport: no saved view nope for contacts\n" ], [ code, err ]
    assert_equal Rapport::CLI::USAGE, run_cli("export", "tasks", "--view", "x").last
  end

  test "search prints results and survives hostile text" do
    Rapport::Search.rebuild!
    out, err, code = run_cli("search", "Jordan", "--json")
    assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
    hits = JSON.parse(out)
    assert_includes hits.map { |row| row.values_at("record_type", "record_id") }, [ "Contact", 201 ]
    assert_equal "/deals/301", hits.find { |row| row["record_type"] == "Task" }["path"]
    assert_match %r{Due 2026-02-15\s+/today}, run_cli("search", "price list").first

    out, _err, code = run_cli("search", 'a "quoted* NEAR -x')
    assert_equal [ Rapport::CLI::OK, "" ], [ code, out ]
    assert_equal 2, run_cli("search").last
  end

  test "search finds a formatted phone number by its digits and --rebuild keeps it" do
    contact = Contact.create!(first_name: "Dial", last_name: "Tone", phone: "+1 (555) 123-4567")
    [ "5551234567", "1234567", "555123" ].each do |query|
      out, err, code = run_cli("search", query, "--json")
      assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
      assert_equal [ [ "Contact", contact.id ] ], JSON.parse(out).map { |r| r.values_at("record_type", "record_id") }, query
    end

    assert_equal Rapport::CLI::OK, run_cli("search", "--rebuild").last
    out, _err, _code = run_cli("search", "5551234567")
    assert_equal 1, out.lines.size
    assert_match(/\AContact\t#{contact.id}\tDial Tone\t/, out)
  end

  test "export --view follows --as or RAPPORT_USER for @me, and says so when there is nobody" do
    SavedView.create!(shared: true, record_type: "Deal", key: "mine", name: "Mine", filters: [ { "field" => "owner", "op" => "eq", "value" => "@me" } ])
    mine = Deal.active.where(owner: users(:owner)).order(:id).pluck(:id)
    assert mine.any?

    out, err, code = run_cli("export", "deals", "--view", "mine", "--as", "owner@example.com", "--json")
    assert_equal [ Rapport::CLI::OK, "" ], [ code, err ]
    assert_equal mine, JSON.parse(out).map { |d| d["id"] }

    out, err, code = run_cli("export", "deals", "--view", "mine", "--json")
    assert_equal Rapport::CLI::OK, code
    assert_match "note: @me matches nothing", err
    assert_empty JSON.parse(out)

    _out, err, code = run_cli("export", "deals", "--view", "mine", "--as", "nobody@example.com")
    assert_equal Rapport::CLI::NOT_FOUND, code
    assert_match "User not found", err
  end
end
