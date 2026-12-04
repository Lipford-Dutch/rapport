require "test_helper"

class RapportSearchTest < ActiveSupport::TestCase
  setup { Rapport::Search.rebuild! }

  def hits(text)
    Rapport::Search.query(text).map { |r| [ r.record_type, r.record_id ] }
  end

  test "finds a contact by a core field" do
    assert_includes hits("Jordan"), [ "Contact", 201 ]
    assert_includes hits("morning calls"), [ "Contact", 201 ]
  end

  test "finds a record by a custom field value" do
    assert_includes hits("Preferred"), [ "Contact", 201 ]
    assert_equal [ [ "Company", 101 ] ], hits("West")
  end

  test "finds a record by a tag" do
    assert_includes hits("wholesale"), [ "Contact", 201 ]
  end

  test "finds an activity by its body and points at its subject" do
    result = Rapport::Search.query("pricing renewal").find { |r| r.record_type == "Activity" }
    assert_equal 501, result.record_id
    assert_equal contacts(:jordan), result.record.subject
    assert_equal "Contact", result.to_cli_hash[:subject_type]
  end

  test "system entries are not indexed" do
    assert_not_includes hits("Marked as won"), [ "Activity", 503 ]
  end

  test "the last word matches as a prefix" do
    assert_includes hits("Jord"), [ "Contact", 201 ]
    assert_not_includes hits("Jord Ellis"), [ "Contact", 201 ]
  end

  test "the title ranks above the body" do
    found = hits("Northstar")
    assert_operator found.index([ "Company", 101 ]), :<, found.index([ "Contact", 201 ])
  end

  test "the snippet marks the match" do
    result = Rapport::Search.query("morning").find { |r| r.record_id == 201 }
    assert_includes result.snippet_parts, [ "morning", true ]
    assert_includes result.plain_snippet, "Prefers morning calls"
  end

  test "an update keeps the index in step" do
    contact = contacts(:jordan)
    contact.update!(notes: "Collects vintage maps", custom_fields: { referral_source: "Trade show" }, tag_list: "collector")

    assert_includes hits("vintage"), [ "Contact", 201 ]
    assert_includes hits("collector"), [ "Contact", 201 ]
    assert_includes hits("trade show"), [ "Contact", 201 ]
    assert_not_includes hits("morning"), [ "Contact", 201 ]
    assert_not_includes hits("wholesale"), [ "Contact", 201 ]
  end

  test "a new record and a new activity are indexed" do
    company = Company.create!(name: "Quillfeather Paper")
    company.activities.create!(kind: "meeting", body: "Toured the zeppelin hangar")

    assert_equal [ [ "Company", company.id ] ], hits("quillfeather")
    assert_equal [ "Activity" ], Rapport::Search.query("zeppelin").map(&:record_type)
  end

  test "archived records stay searchable and are marked" do
    contacts(:jordan).archive!
    result = Rapport::Search.query("Jordan").find { |r| r.record_id == 201 && r.record_type == "Contact" }
    assert result.archived

    devon = Rapport::Search.query("Devon").find { |r| r.record_type == "Contact" }
    assert devon.archived
    assert_not Rapport::Search.query("Maya").first.archived
  end

  test "deleting the index and rebuilding gives the same results" do
    queries = [ "Jordan", "Northstar", "pricing", "West", "wholesale", "Harbor", "renewal", "555" ]
    before = queries.map { |q| hits(q) }

    ActiveRecord::Base.connection.execute("DELETE FROM search_entries")
    assert_equal 0, Rapport::Search.count
    assert_empty hits("Jordan")

    Rapport::Search.rebuild!
    assert_equal before, queries.map { |q| hits(q) }
    assert before.all?(&:any?), "every fixed query should find something"
  end

  test "hostile query strings neither raise nor change meaning" do
    hostile = [
      '"', '""', '"unterminated', "*", "**", "NEAR", "NEAR(", "a NEAR b", "-x", "- -", ":", "title:Jordan",
      "AND", "OR", "NOT", "Jordan OR Maya", "Jordan NOT Ellis", "^Jordan", "(", ")", "{}", "[]",
      "a \"quoted* NEAR -x", "'; DROP TABLE contacts; --", "\u0000", "\u0002\u0003", "%", "_", "\\",
      "Jordan*", "body:pricing", "x" * 5000, "🙂", "   "
    ]
    hostile.each do |text|
      assert_kind_of Array, Rapport::Search.query(text), "query #{text.inspect}"
    end

    # Operators are words to match, not syntax: OR would otherwise find both people.
    assert_empty hits("Jordan OR Maya")
    assert_equal hits("Jordan not Ellis"), hits("Jordan NOT Ellis")
    assert_equal hits("title Jordan"), hits("title:Jordan")
    assert_equal hits("Jordan"), hits('"Jordan')
    assert_empty hits("NEAR")
    assert Contact.exists?(201)
  end

  test "a pack's custom fields are searchable once it is installed" do
    result = Rapport::Packs::Installer.install(Rails.root.join("packs/general"), force: true)
    assert result.success?, result.errors.join("\n")

    companies(:harbor).update!(custom_fields: { size: "51-200" })
    assert_includes hits("51 200"), [ "Company", 102 ]

    contacts(:maya).update!(custom_fields: { source: "Outbound" })
    assert_includes hits("outbound"), [ "Contact", 202 ]
  end

  test "pack sample data is searchable after install" do
    result = Rapport::Packs::Installer.install(Rails.root.join("packs/general"), sample: true, force: true, owner: users(:owner))
    assert result.success?, result.errors.join("\n")

    assert_includes hits("Alder Pine"), [ "Company", Company.find_by!(external_id: "gen-co-1").id ]
    assert_includes hits("warehouse rollout"), [ "Deal", Deal.find_by!(external_id: "gen-d-2").id ]
    assert_includes hits("Clara"), [ "Contact", Contact.find_by!(external_id: "gen-c-1").id ]
  end

  test "an empty query returns nothing" do
    assert_empty Rapport::Search.query("")
    assert_empty Rapport::Search.query("  -- ")
  end
end
