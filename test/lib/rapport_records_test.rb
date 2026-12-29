require "test_helper"

class RapportRecordsTest < ActiveSupport::TestCase
  setup do
    @owner = users(:owner)
    @member = users(:member)
    @inactive = users(:deactivated_member)
  end

  test "list returns bounded active records in id order and supports include_all, limit, and offset" do
    contacts = Rapport::Records.list("contacts")
    assert_equal [ 201, 202 ], contacts.map { |c| c[:id] }

    limited = Rapport::Records.list("deals", limit: 2, offset: 1)
    assert_equal [ 302, 303 ], limited.map { |d| d[:id] }

    all_deals = Rapport::Records.list("deals", include_all: true)
    assert_includes all_deals.map { |d| d[:id] }, 304

    open_tasks = Rapport::Records.list("tasks")
    assert_not_includes open_tasks.map { |t| t[:id] }, 403
    all_tasks = Rapport::Records.list("tasks", include_all: true)
    assert_includes all_tasks.map { |t| t[:id] }, 403

    activities = Rapport::Records.list("activities")
    assert_equal [ 501, 502, 503 ], activities.map { |a| a[:id] }

    deal_activities = Rapport::Records.list("activities", subject_type: "deal", subject_id: 301)
    assert_equal [ 502 ], deal_activities.map { |a| a[:id] }
  end

  test "show returns one record hash and raises NotFound for unknown id" do
    contact = Rapport::Records.show("contacts", 201)
    assert_equal "Jordan", contact[:first_name]
    assert_equal "Preferred", contact[:custom]["account_tier"]
    assert_equal %w[vip wholesale], contact[:tags]

    assert_raises(Rapport::Records::NotFound) { Rapport::Records.show("contacts", 999_999) }
    assert_raises(Rapport::Records::NotFound) { Rapport::Records.show("contacts", "abc") }
  end

  test "writes reject missing, unknown, and deactivated acting users before mutating" do
    assert_no_difference "Contact.count" do
      assert_raises(Rapport::Records::UserNotFound) do
        Rapport::Records.create("contacts", { first_name: "Test" }, actor: nil)
      end

      assert_raises(Rapport::Records::UserNotFound) do
        Rapport::Records.create("contacts", { first_name: "Test" }, actor: "nobody@example.com")
      end

      assert_raises(Rapport::Records::UserNotFound) do
        Rapport::Records.create("contacts", { first_name: "Test" }, actor: @inactive.email_address)
      end
    end
  end

  test "create and update contacts, companies, deals, tasks, and activities with custom fields and tags" do
    contact = Rapport::Records.create(
      "contacts",
      {
        first_name: "Casey",
        last_name: "Nguyen",
        email: "casey@example.com",
        custom: { account_tier: "Preferred", priority_score: 90 },
        tags: %w[vip inbound]
      },
      actor: @owner.email_address
    )
    assert_equal "Casey", contact[:first_name]
    assert_equal({ "account_tier" => "Preferred", "priority_score" => 90 }, contact[:custom])
    assert_equal %w[inbound vip], contact[:tags]

    updated_contact = Rapport::Records.update(
      "contacts",
      contact[:id],
      { title: "Director", custom: { priority_score: 95 }, tags: %w[vip] },
      actor: @owner.email_address
    )
    assert_equal "Director", updated_contact[:title]
    assert_equal 95, updated_contact[:custom]["priority_score"]
    assert_equal %w[vip], updated_contact[:tags]

    company = Rapport::Records.create(
      "companies",
      { name: "Beacon Supply", website: "https://beacon.example", custom: { region: "East" }, tags: [ "partner" ] },
      actor: @owner.email_address
    )
    assert_equal "Beacon Supply", company[:name]
    assert_equal({ "region" => "East" }, company[:custom])
    assert_equal [ "partner" ], company[:tags]

    deal = Rapport::Records.create(
      "deals",
      { name: "Beacon Q3", contact_id: contact[:id], value: "2500.00", stage_key: "qualified", custom: { deal_priority: "High" }, tags: [ "q3" ] },
      actor: @member.email_address
    )
    assert_equal "qualified", deal[:stage_key]
    assert_equal @member.id, deal[:owner_id]
    assert_equal({ "deal_priority" => "High" }, deal[:custom])
    assert_equal [ "q3" ], deal[:tags]

    task = Rapport::Records.create(
      "tasks",
      { title: "Send proposal", due_on: "2026-03-10", subject_type: "deal", subject_id: deal[:id] },
      actor: @member.email_address
    )
    assert_equal "Deal", task[:subject_type]
    assert_equal deal[:id], task[:subject_id]
    assert_equal @member.id, task[:owner_id]

    activity = Rapport::Records.create(
      "activities",
      { subject_type: "contact", subject_id: contact[:id], kind: "call", body: "Intro call" },
      actor: @member.email_address,
      agent_name: "Codex"
    )
    assert_equal "Contact", activity[:subject_type]
    assert_equal @member.id, activity[:user_id]
    assert_equal "Codex", activity[:agent_name]
  end

  test "invalid write of each record type raises ValidationError with model messages" do
    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.create("contacts", { last_name: "NoFirst" }, actor: @owner.email_address)
    end
    assert_includes err.messages, "First name can't be blank"

    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.create("companies", { name: "Bad Site", website: "not-a-url" }, actor: @owner.email_address)
    end
    assert_match(/Website must start with http/, err.message)

    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.create("deals", { name: "Bad Deal", contact_id: 201, value: -10 }, actor: @owner.email_address)
    end
    assert_match(/Value must be greater than or equal to 0/, err.message)

    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.create("tasks", { title: "No due date" }, actor: @owner.email_address)
    end
    assert_includes err.messages, "Due on can't be blank"

    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.create("activities", { subject_type: "contact", subject_id: 201, kind: "fax", body: "Hi" }, actor: @owner.email_address)
    end
    assert_match(/Kind is not included in the list/, err.message)
  end

  test "deal lifecycle actions, complete_task, and log_activity delegate to models and attribute agent" do
    moved = Rapport::Records.move_deal(301, stage: "proposal", actor: @member.email_address, agent_name: "Claude")
    assert_equal "proposal", moved[:stage_key]
    entry = Deal.find(301).activities.first
    assert entry.system_entry?
    assert_equal @member.id, entry.user_id
    assert_equal "Claude", entry.agent_name
    assert_equal "Claude · Sam Chen", entry.author_label

    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.lose_deal(301, reason: "", actor: @member.email_address)
    end
    assert_includes err.messages, "Lost reason can't be blank"

    lost = Rapport::Records.lose_deal(301, reason: "Budget frozen", actor: @member.email_address, agent_name: "Claude")
    assert_equal "lost", lost[:status]
    assert_equal "Budget frozen", lost[:lost_reason]

    reopened = Rapport::Records.reopen_deal(301, actor: @owner.email_address)
    assert_equal "open", reopened[:status]

    won = Rapport::Records.win_deal(301, actor: @owner.email_address, agent_name: "Claude")
    assert_equal "won", won[:status]

    done_task = Rapport::Records.complete_task(401, actor: @owner.email_address)
    assert_not_nil done_task[:completed_at]

    logged = Rapport::Records.log_activity(
      subject_type: "contact",
      subject_id: 201,
      kind: "note",
      body: "Follow-up summary",
      actor: @member.email_address,
      agent_name: "Claude"
    )
    assert_equal "Claude", logged[:agent_name]
    assert_equal @member.id, logged[:user_id]
  end

  test "search and describe_fields return bounded results and active field definitions" do
    Rapport::Search.rebuild!
    results = Rapport::Records.search("Jordan")
    assert results.any? { |r| r[:record_type] == "Contact" && r[:record_id] == 201 }

    fields = Rapport::Records.describe_fields("Contact")
    keys = fields["Contact"].map { |f| f[:key] }
    assert_includes keys, "account_tier"
    assert_includes keys, "priority_score"
    assert_not_includes keys, "legacy_code"
  end

  test "company upsert tries external ID, then website, then name unless a field is explicit" do
    attrs = { "external_id" => "comp-northstar", "website" => "https://www.harborbooks.example/", "name" => "Northstar Supply" }
    assert_equal companies(:northstar), Rapport::Records.find_upsert_match("company", attrs)
    attrs.delete("external_id")
    assert_equal companies(:harbor), Rapport::Records.find_upsert_match("company", attrs)
    assert_equal companies(:northstar), Rapport::Records.find_upsert_match("company", attrs, match_by: "name")
    attrs["website"] = "https://unmatched.example"
    assert_equal companies(:northstar), Rapport::Records.find_upsert_match("company", attrs)
    assert_nil Rapport::Records.find_upsert_match("company", attrs, match_by: "website")
  end

  test "writes reject unknown, non-settable, unknown custom, and retired custom keys without mutating" do
    assert_no_difference "Contact.count" do
      err = assert_raises(Rapport::Records::ValidationError) do
        Rapport::Records.create(
          "contacts",
          {
            first_name: "Probe",
            archived_at: "2020-01-01",
            id: 7777,
            custom_values: { x: 1 },
            custom: { nope_key: "v", legacy_code: "old" }
          },
          actor: @owner.email_address
        )
      end
      assert_match(/archived_at/, err.message)
      assert_match(/id/, err.message)
      assert_match(/custom_values/, err.message)
      assert_match(/nope_key/, err.message)
      assert_match(/account_tier/, err.message)
      assert_match(/legacy_code.*retired/i, err.message)
    end

    deal = Deal.find(301)
    original_stage_id = deal.stage_id
    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.update(
        "deals",
        301,
        { status: "won", stage_id: 999 },
        actor: @owner.email_address
      )
    end
    assert_match(/status.*close_deal/i, err.message)
    assert_match(/stage_id.*move_deal_stage/i, err.message)
    assert_equal "open", deal.reload.status
    assert_equal original_stage_id, deal.stage_id
  end

  test "list supports saved view keys and raises NotFound on unknown view" do
    deals = Rapport::Records.list("deals", view: "high_value")
    assert_equal [ 305, 301 ], deals.map { |d| d[:id] }

    assert_raises(Rapport::Records::NotFound) do
      Rapport::Records.list("deals", view: "does_not_exist")
    end
  end

  test "activity update enforces editable_by? and blocks reparenting" do
    activity = Rapport::Records.create(
      "activities",
      { subject_type: "contact", subject_id: contacts(:jordan).id, kind: "note", body: "Original note" },
      actor: @member.email_address
    )

    # Another member (even owner) cannot edit someone else's activity.
    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.update("activities", activity[:id], { body: "Hijacked" }, actor: @owner.email_address)
    end
    assert_match(/edit/i, err.message)
    assert_equal "Original note", Activity.find(activity[:id]).body

    # The author cannot reparent an existing activity.
    err = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.update(
        "activities",
        activity[:id],
        { subject_type: "Company", subject_id: companies(:northstar).id },
        actor: @member.email_address
      )
    end
    assert_match(/subject_type/, err.message)
    assert_match(/subject_id/, err.message)
    reloaded = Activity.find(activity[:id])
    assert_equal "Contact", reloaded.subject_type
    assert_equal contacts(:jordan).id, reloaded.subject_id

    # The author can still edit the body/kind of their own activity.
    updated = Rapport::Records.update("activities", activity[:id], { body: "Edited by author" }, actor: @member.email_address)
    assert_equal "Edited by author", updated[:body]
  end
end

class RapportRecordsPipelinesTest < ActiveSupport::TestCase
  setup do
    SavedView.create!(shared: true, record_type: "Deal", key: "mine", name: "Mine",
      filters: [ { "field" => "owner", "op" => "eq", "value" => "@me" } ])
  end

  test "list takes a pipeline key for deals only" do
    assert_equal [ 305 ], Rapport::Records.list("deals", pipeline: "long").map { |d| d[:id] }
    assert_not_includes Rapport::Records.list("deals", pipeline: "default").map { |d| d[:id] }, 305
    assert_raises(Rapport::Records::NotFound) { Rapport::Records.list("deals", pipeline: "nope") }
    assert_raises(Rapport::Records::ValidationError) { Rapport::Records.list("contacts", pipeline: "default") }
  end

  test "@me in a view means the acting member; with none it matches nothing and says so" do
    result = Rapport::Records.list_result("deals", view: "mine", actor: users(:member).email_address)
    assert_equal Deal.active.where(owner: users(:member)).order(:id).pluck(:id), result.rows.map { |d| d[:id] }
    assert_empty result.notes

    nobody = Rapport::Records.list_result("deals", view: "mine")
    assert_empty nobody.rows
    assert_equal [ Rapport::Views::Tokens::NO_USER_NOTE ], nobody.notes
  end

  test "a view whose value does not fit its field matches nothing and the note says which filter" do
    view = SavedView.create!(shared: true, record_type: "Deal", name: "Odd value")
    view.update_column(:filters, [ { "field" => "value", "op" => "gt", "value" => "abc" } ])
    result = Rapport::Records.list_result("deals", view: "odd_value", actor: users(:owner).email_address)
    assert_empty result.rows
    assert_equal [ "Value is greater than abc: abc is not a number, so this filter matches nothing" ], result.notes
  end

  test "moving a deal resolves the stage key inside the deal's own pipeline" do
    error = assert_raises(Rapport::Records::NotFound) do
      Rapport::Records.move_deal(301, stage: "step-3", actor: users(:owner))
    end
    assert_match "not in the Sales pipeline", error.message
    assert_equal "step-3", Rapport::Records.move_deal(305, stage: "step-3", actor: users(:owner))[:stage_key]
  end

  test "MCP tool descriptions group stages by active pipeline, primary first, and list_records takes a pipeline" do
    deals(:long_deal).win!(by: users(:owner))
    summary = Rapport::Mcp::SchemaBuilder.stages_summary
    assert_match(/\ASales pipeline \[default\] \(primary\): lead \(Lead\)/, summary)
    assert_match "Long pipeline [long]: step-1", summary

    pipelines(:long).archive!
    assert_no_match "[long]", Rapport::Mcp::SchemaBuilder.stages_summary

    tool = Rapport::Mcp::ReadTools.list_records_tool(users(:member))
    response = tool.call(type: "deal", pipeline: "long", include_all: true)
    assert_equal [ 305 ], JSON.parse(response.content.first[:text])["data"].map { |d| d["id"] }
    mine = JSON.parse(tool.call(type: "deal", view: "mine").content.first[:text])["data"]
    assert_equal Deal.active.where(owner: users(:member)).count, mine.size
    unattended = JSON.parse(Rapport::Mcp::ReadTools.list_records_tool(nil).call(type: "deal", view: "mine").content.first[:text])
    assert_equal [], unattended["data"]
    assert_equal [ Rapport::Views::Tokens::NO_USER_NOTE ], unattended["notes"]
  end

  test "a member deactivated after the caller loaded them can no longer write" do
    held = users(:member)
    assert held.active?
    User.find(held.id).deactivate!
    assert held.active?, "the caller's copy is stale"

    error = assert_raises(Rapport::Records::UserNotFound) do
      Rapport::Records.create("contact", { "first_name" => "Ghost", "last_name" => "Write" }, actor: held)
    end
    assert_match(/deactivated/, error.message)
    assert_not Contact.exists?(first_name: "Ghost")
  end

  test "a deal created in a pipeline that does not exist is refused, by key and by id" do
    attrs = { "name" => "Ghost pipeline", "contact_id" => contacts(:jordan).id }
    assert_no_difference -> { Deal.count } do
      error = assert_raises(Rapport::Records::ValidationError) do
        Rapport::Records.create("deal", attrs.merge("pipeline_key" => "does_not_exist"), actor: users(:owner))
      end
      assert_match "Pipeline 'does_not_exist' not found", error.message

      error = assert_raises(Rapport::Records::ValidationError) do
        Rapport::Records.create("deal", attrs.merge("pipeline_id" => 999_999), actor: users(:owner))
      end
      assert_match "Pipeline 999999 not found", error.message
    end

    created = Rapport::Records.create("deal", attrs.merge("pipeline_key" => "default"), actor: users(:owner))
    assert_equal pipelines(:default).id, created[:pipeline_id]
  end

  test "system entries are read-only and archived deals stay put through the service layer" do
    moved = Rapport::Records.move_deal(deals(:renewal).id, stage: "proposal", actor: users(:owner))
    entry = Activity.where(subject_type: "Deal", subject_id: moved[:id], system_entry: true).last
    error = assert_raises(Rapport::Records::ValidationError) do
      Rapport::Records.update("activity", entry.id, { "body" => "Tampered" }, actor: users(:owner))
    end
    assert_match "cannot be changed", error.message

    archived = deals(:archived_deal)
    error = assert_raises(Rapport::Records::ValidationError) { Rapport::Records.win_deal(archived.id, actor: users(:owner)) }
    assert_match "archived; restore it first", error.message
    assert archived.reload.open?
  end

  test "the MCP server checks its member again before a read" do
    held = users(:member)
    ok = Rapport::Mcp::Server.safely(held) { Rapport::Mcp::Server.json_response({ fine: true }) }
    assert_not ok.error?

    User.find(held.id).deactivate!
    ran = false
    refused = Rapport::Mcp::Server.safely(held) { ran = true }
    assert refused.error?
    assert_not ran
    assert_match "deactivated", refused.content.first[:text]
  end
end
