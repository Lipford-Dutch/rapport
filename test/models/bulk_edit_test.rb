require "test_helper"

class BulkEditTest < ActiveSupport::TestCase
  setup do
    Current.session = users(:owner).sessions.create!
  end

  teardown do
    Current.reset
  end

  def perform(record_type, ids, action, **options)
    BulkEdit.new(record_type: record_type, ids: ids, action: action, **options).perform
  end

  test "adds a normalized tag, leaving records that already have it alone" do
    jordan = contacts(:jordan)
    maya = contacts(:maya)

    result = perform("contacts", [ jordan.id, maya.id ], "add_tag", tag: "  #VIP ")

    assert_equal [ maya ], result.updated
    assert_equal [ jordan ], result.unchanged
    assert_empty result.skipped
    assert_equal %w[vip], maya.reload.tag_names
    assert_equal %w[vip wholesale], jordan.reload.tag_names
    assert_equal "1 contact tagged; 1 contact already tagged.", result.summary
  end

  test "adding a tag no record has yet creates it once" do
    assert_difference -> { Tag.count }, 1 do
      perform("companies", [ companies(:northstar).id, companies(:harbor).id ], "add_tag", tag: "Key account")
    end
    assert_equal [ "key account", "partner" ], companies(:northstar).reload.tag_names
    assert_equal [ "key account" ], companies(:harbor).reload.tag_names
  end

  test "removes a tag and keeps the others" do
    result = perform("contacts", [ contacts(:jordan).id, contacts(:maya).id ], "remove_tag", tag: "vip")

    assert_equal [ contacts(:jordan) ], result.updated
    assert_equal [ contacts(:maya) ], result.unchanged
    assert_equal %w[wholesale], contacts(:jordan).reload.tag_names
    assert_equal "1 contact untagged; 1 contact already without the tag.", result.summary
  end

  test "archives and restores contacts, companies and deals" do
    result = perform("contacts", [ contacts(:jordan).id, contacts(:archived_contact).id ], "archive")
    assert_equal [ contacts(:jordan) ], result.updated
    assert_equal [ contacts(:archived_contact) ], result.unchanged
    assert contacts(:jordan).reload.archived?

    result = perform("companies", [ companies(:archived_company).id ], "restore")
    assert_equal "1 company restored.", result.summary
    assert_not companies(:archived_company).reload.archived?

    result = perform("deals", [ deals(:renewal).id, deals(:archived_deal).id ], "archive")
    assert_equal "1 deal archived; 1 deal already archived.", result.summary
    assert deals(:renewal).reload.archived?
  end

  test "hands deals to another active member" do
    result = perform("deals", [ deals(:renewal).id, deals(:long_deal).id ], "change_owner", owner_id: users(:member).id)

    assert_equal [ deals(:renewal) ], result.updated
    assert_equal [ deals(:long_deal) ], result.unchanged
    assert_equal users(:member), deals(:renewal).reload.owner
  end

  test "refuses a deactivated member as the new owner" do
    error = assert_raises(BulkEdit::Invalid) do
      perform("deals", [ deals(:renewal).id ], "change_owner", owner_id: users(:deactivated_member).id)
    end
    assert_match "active member", error.message
    assert_equal users(:owner), deals(:renewal).reload.owner
  end

  test "moves open deals to a stage, recording the change, and skips deals the rules refuse" do
    proposal = stages(:proposal)
    renewal = deals(:renewal)

    result = nil
    assert_difference -> { DealStageChange.where(deal: renewal).count }, 1 do
      result = perform("deals",
        [ renewal.id, deals(:pilot).id, deals(:archived_deal).id, deals(:long_deal).id ],
        "move_stage", stage_id: proposal.id)
    end

    assert_equal [ renewal ], result.updated
    assert_equal proposal, renewal.reload.stage
    assert renewal.activities.exists?(body: "Moved from Qualified to Proposal")
    assert_equal users(:owner), renewal.stage_changes.order(:id).last.changed_by

    skipped = result.skipped.to_h
    assert_equal [ deals(:pilot), deals(:archived_deal), deals(:long_deal) ].sort_by(&:id), skipped.keys.sort_by(&:id)
    assert_match "reopen it first", skipped[deals(:pilot)]
    assert_match "archived", skipped[deals(:archived_deal)]
    assert_match "Long pipeline", skipped[deals(:long_deal)]
    assert_equal stages(:long_3), deals(:long_deal).reload.stage
    assert_equal "1 deal moved; 3 deals skipped.", result.summary
    assert_includes result.skipped_details.join, "Northstar pilot:"
  end

  test "refuses what it cannot do before touching any record" do
    ids = [ contacts(:jordan).id ]
    {
      [ "contacts", [], "archive", {} ] => "Select at least one contact",
      [ "contacts", ids, "explode", {} ] => "Choose what to do",
      [ "contacts", ids, "change_owner", { owner_id: users(:member).id } ] => "Choose what to do",
      [ "companies", ids, "move_stage", { stage_id: stages(:lead).id } ] => "Choose what to do",
      [ "contacts", ids, "add_tag", { tag: "  #  " } ] => "Enter a tag",
      [ "contacts", ids, "add_tag", { tag: "x" * (Tag::MAX_NAME_LENGTH + 1) } ] => "at most",
      [ "deals", [ deals(:renewal).id ], "move_stage", { stage_id: 0 } ] => "Choose a stage",
      [ "users", ids, "archive", {} ] => "Unknown record type",
      [ "contacts", [ 0 ], "archive", {} ] => "None of the selected contacts"
    }.each do |(type, picked, action, options), message|
      error = assert_raises(BulkEdit::Invalid, "#{type} #{action}") { perform(type, picked, action, **options) }
      assert_match message, error.message
    end
    assert_not contacts(:jordan).reload.archived?
  end

  test "refuses more than the most records at once" do
    ids = (1..(BulkEdit::MAX_RECORDS + 1)).to_a
    error = assert_raises(BulkEdit::Invalid) { perform("contacts", ids, "archive") }
    assert_match "at most #{BulkEdit::MAX_RECORDS}", error.message
  end

  test "ignores blank and repeated ids" do
    result = perform("contacts", [ "", contacts(:maya).id.to_s, contacts(:maya).id ], "add_tag", tag: "vip")
    assert_equal [ contacts(:maya) ], result.updated
  end

  test "a tag field with commas adds and removes each tag, never one tag holding a comma" do
    maya = contacts(:maya)

    perform("contacts", [ maya.id ], "add_tag", tag: "Spring, #Fair ,, spring")
    assert_equal [ "fair", "spring" ], maya.reload.tag_names
    assert_not Tag.where("name LIKE ?", "%,%").exists?

    perform("contacts", [ maya.id ], "remove_tag", tag: "fair,spring")
    assert_empty maya.reload.tag_names

    error = assert_raises(BulkEdit::Invalid) { perform("contacts", [ maya.id ], "add_tag", tag: " , ,") }
    assert_match "Enter a tag", error.message
    error = assert_raises(BulkEdit::Invalid) { perform("contacts", [ maya.id ], "add_tag", tag: "ok, #{"x" * (Tag::MAX_NAME_LENGTH + 1)}") }
    assert_match "at most", error.message
    assert_empty maya.reload.tag_names
  end

  test "writes the search entries of changed records together, once each" do
    ids = [ deals(:renewal).id, deals(:long_deal).id ]
    statements = []
    callback = ->(*, payload) { statements << [ payload[:name], payload[:sql] ] }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      perform("deals", ids, "add_tag", tag: "quarterly")
    end

    search_writes = statements.each_index.select { |i| statements[i][0] == "Search Index" }
    tagging_writes = statements.each_index.select { |i| statements[i][1].start_with?('INSERT INTO "taggings"') }
    assert_equal 2, search_writes.size
    assert_equal 2, tagging_writes.size
    assert_operator search_writes.min, :>, tagging_writes.max, "search entries are written after every record is saved"
    assert_equal [ deals(:renewal).id, deals(:long_deal).id ].sort,
      Rapport::Search.query("quarterly").map(&:record_id).sort
  end

  test "loads what each record needs once, not once a record" do
    contacts = 6.times.map { |i| Contact.create!(first_name: "Bulk#{i}", company: companies(:harbor), tag_list: "old") }
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:sql].start_with?("BEGIN", "COMMIT", "SAVEPOINT", "RELEASE") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      perform("contacts", contacts.map(&:id), "archive")
    end
    selects = queries.grep(/\ASELECT/)
    assert_operator selects.count { |sql| sql.include?('FROM "tags"') }, :<=, 1, selects.join("\n")
    assert_operator selects.count { |sql| sql.include?('FROM "companies"') }, :<=, 1, selects.join("\n")
  end
end
