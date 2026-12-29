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

  def index_rows
    ActiveRecord::Base.connection.select_rows(
      "SELECT rowid, record_type, record_id, title, body, keys FROM search_entries ORDER BY rowid"
    )
  end

  test "phone keys are each number's digits plus its national and local tails" do
    assert_equal "5551234567 1234567", Rapport::Search.phone_keys("(555) 123-4567")
    assert_equal "15551234567 5551234567 1234567", Rapport::Search.phone_keys("+1 555-123-4567")
    assert_equal "5550141", Rapport::Search.phone_keys("555-0141")
    assert_equal "5551234567 1234567", Rapport::Search.phone_keys("555.123.4567", "555 123 4567", nil, "")
    assert_equal "5551234567 1234567", Rapport::Search.phone_keys("５５５-１２３-４５６７")
    assert_equal "", Rapport::Search.phone_keys("x12", "ext", nil)
  end

  test "digit-only queries find formatted phone numbers once each" do
    formats = [ "(555) 123-4567", "+1 555-123-4567", "555.123.4567", "+1 (555) 123 4567" ]
    contacts = formats.map.with_index { |phone, i| Contact.create!(first_name: "Phone#{i}", phone: phone) }
    company = Company.create!(name: "Dialtone Works", phone: "555/123/4567")
    expected = (contacts.map { |c| [ "Contact", c.id ] } + [ [ "Company", company.id ] ]).sort

    [ "5551234567", "555123", "1234567", "15551234567", "+1 555 123 4567", "+15551234567",
      "555-123-4567", "(555) 123-4567", "555 123 4567", "555.123.4567" ].each do |query|
      found = hits(query)
      assert_equal found.uniq, found, "duplicate hits for #{query.inspect}"
      assert_equal expected, found.sort, "query #{query.inspect}"
    end

    assert_empty hits("5559999999")
    assert_empty hits("1234568")
  end

  test "digit queries still find short fixture numbers and text queries are unchanged" do
    assert_equal [ [ "Contact", 201 ] ], hits("5550141")
    assert_equal [ [ "Contact", 201 ] ], hits("555-0141")
    assert_equal [ [ "Contact", 201 ] ], hits("0141")
    expected = [ [ "Company", 101 ], [ "Company", 102 ], [ "Company", 103 ],
      [ "Contact", 201 ], [ "Contact", 202 ], [ "Contact", 203 ] ]
    assert_equal expected, hits("555").sort
    assert_includes hits("Jordan"), [ "Contact", 201 ]
  end

  test "a digit-only match marks the digits in the snippet" do
    Contact.create!(first_name: "Snippet", last_name: "Phone", phone: "(555) 123-4567")
    result = Rapport::Search.query("5551234567").first
    assert_equal "Snippet Phone", result.title
    assert result.snippet_parts.any?(&:last), "expected a highlighted part in #{result.snippet.inspect}"
  end

  test "phone-type custom field values are indexed as digits" do
    CustomField.create!(record_type: "Deal", key: "site_phone", label: "Site phone", field_type: "phone")
    deal = deals(:renewal)
    deal.update!(custom_fields: { site_phone: "(555) 246-8100" })

    assert_includes hits("5552468100"), [ "Deal", deal.id ]
    assert_includes hits("2468100"), [ "Deal", deal.id ]
  end

  test "phone lifecycle updates keep the index in step and match a rebuild" do
    contact = Contact.create!(first_name: "Lifecycle", phone: "(555) 300-1000")
    company = Company.create!(name: "Lifecycle Co", phone: "+1 555-300-2000")
    assert_equal [ [ "Contact", contact.id ] ], hits("5553001000")
    assert_equal [ [ "Company", company.id ] ], hits("5553002000")

    contact.update!(phone: "555.300.1111")
    assert_empty hits("5553001000")
    assert_equal [ [ "Contact", contact.id ] ], hits("5553001111")

    company.update!(phone: nil)
    assert_empty hits("5553002000")
    assert_includes hits("Lifecycle"), [ "Company", company.id ]

    contact.archive!
    assert Rapport::Search.query("5553001111").sole.archived
    contact.restore!
    assert_not Rapport::Search.query("5553001111").sole.archived

    after_lifecycle = index_rows
    Rapport::Search.rebuild!
    assert_equal after_lifecycle, index_rows

    contact.destroy!
    assert_empty hits("5553001111")
    after_destroy = index_rows
    Rapport::Search.rebuild!
    assert_equal after_destroy, index_rows
  end

  test "bulk and import indexing write the same rows as a rebuild" do
    contact = Contact.create!(first_name: "Bulk", phone: "(555) 400-1000")
    Rapport::Search.deferring { contact.update!(phone: "(555) 400-2000") }
    Rapport::Search.index_all([ contact ])
    indexed = index_rows

    Rapport::Search.rebuild!
    assert_equal indexed, index_rows
    assert_equal [ [ "Contact", contact.id ] ], hits("5554002000")
  end

  test "deleting the index and rebuilding gives the same results" do
    queries = [ "Jordan", "Northstar", "pricing", "West", "wholesale", "Harbor", "renewal", "555", "5550141", "555-0100" ]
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
      "Jordan*", "body:pricing", "x" * 5000, "🙂", "   ", "(((", "+", "1" * 5000, "+1 (555) OR 0141",
      "keys:5550141", "555 NEAR 0141", "-5550141"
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

  test "task callbacks match a rebuild and use current parent visibility" do
    task = Task.create!(title: "Check skylight", owner: users(:member), due_on: Date.current)
    assert_equal "/today", Rapport::Search.query("skylight").sole.task_path
    task.update!(title: "Check transom", subject: contacts(:maya))
    assert_empty hits("skylight")
    task.complete!
    result = Rapport::Search.query("transom").sole
    assert_equal [ true, "Maya Patel", "/contacts/202" ], result.to_cli_hash.values_at(:done, :subject_name, :path)
    assert_not result.archived
    contacts(:maya).archive!
    assert Rapport::Search.query("transom").sole.archived
    live = index_rows
    Rapport::Search.rebuild!
    assert_equal live, index_rows
    task.destroy!
    assert_empty hits("transom")
  end

  test "results show expected summary lines per record type and never leak raw index text or external id" do
    contact_result = Rapport::Search.query("Jordan").find { |r| r.record_type == "Contact" && r.record_id == 201 }
    assert_equal "Northstar Supply · jordan@northstar.example · 555-0141", contact_result.plain_summary
    assert_nil contact_result.matched_field
    assert_not_includes contact_result.plain_snippet, "cont-jordan"
    assert_not_includes contact_result.plain_snippet, "Prefers morning calls"

    company_result = Rapport::Search.query("Cedar Mill").find { |r| r.record_type == "Company" && r.record_id == 103 }
    assert_equal "cedarmill.example · 555-0109", company_result.plain_summary
    assert_nil company_result.matched_field
    assert_not_includes company_result.plain_snippet, "comp-cedar"
    assert_not_includes company_result.plain_snippet, "Bangor"

    deal_result = Rapport::Search.query("Northstar renewal").find { |r| r.record_type == "Deal" && r.record_id == 301 }
    assert_equal "Jordan Ellis · Qualified · $4,200.00", deal_result.plain_summary
    assert_nil deal_result.matched_field
    assert_not_includes deal_result.plain_snippet, "deal-renewal"

    task_result = Rapport::Search.query("Call Jordan").find { |r| r.record_type == "Task" && r.record_id == 401 }
    assert_equal "Northstar renewal · Due 2026-02-01", task_result.plain_summary
    assert_nil task_result.matched_field
  end

  test "matches in custom fields, notes, tags or other fields add a labelled matched_in line, never external_id" do
    CustomField.create!(record_type: "Contact", key: "referred_by", label: "Referred by", field_type: "text")
    contacts(:jordan).update!(custom_fields: { referred_by: "Henrietta Quill" })

    cf_result = Rapport::Search.query("Henrietta").find { |r| r.record_id == 201 }
    assert_equal "Northstar Supply · jordan@northstar.example · 555-0141", cf_result.plain_summary
    assert_equal "Referred by", cf_result.matched_field
    assert_equal "Henrietta Quill", cf_result.plain_matched_value
    assert_includes cf_result.matched_value_parts, [ "Henrietta", true ]
    assert_equal({ field: "Referred by", value: "Henrietta Quill" }, cf_result.to_cli_hash[:matched_in])

    note_result = Rapport::Search.query("morning").find { |r| r.record_id == 201 }
    assert_equal "Notes", note_result.matched_field
    assert_includes note_result.plain_matched_value, "Prefers morning calls"
    assert_includes note_result.matched_value_parts, [ "morning", true ]

    tag_result = Rapport::Search.query("wholesale").find { |r| r.record_id == 201 }
    assert_equal "Tag", tag_result.matched_field
    assert_equal "wholesale", tag_result.plain_matched_value

    ext_result = Rapport::Search.query("cont-jordan").find { |r| r.record_id == 201 }
    assert ext_result, "external_id still matches in the index"
    assert_nil ext_result.matched_field
    assert_not_includes ext_result.plain_snippet, "cont-jordan"
    assert_not_includes ext_result.to_cli_hash[:summary], "cont-jordan"
  end

  test "deal search summaries use the workspace currency and task note matches say Notes" do
    previous_currency = Rapport::Money.code
    Rapport::Money.code = "EUR"
    deal_result = Rapport::Search.query("Northstar renewal").find { |r| r.record_type == "Deal" && r.record_id == 301 }
    assert_equal "Jordan Ellis · Qualified · #{Rapport::Money.format(4200, code: 'EUR')}", deal_result.plain_summary

    task = Task.create!(title: "Send packet", notes: "Include the courier tracking receipt.", owner: users(:member), due_on: Date.current)
    task_result = Rapport::Search.query("courier").find { |r| r.record_type == "Task" && r.record_id == task.id }
    assert_equal "Notes", task_result.matched_field
    assert_includes task_result.plain_matched_value, "courier tracking receipt"
    assert_includes task_result.matched_value_parts, [ "courier", true ]
  ensure
    Rapport::Money.code = previous_currency if previous_currency
  end
end
