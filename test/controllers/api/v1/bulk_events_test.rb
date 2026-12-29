require "test_helper"

class BulkEventsTest < ActionDispatch::IntegrationTest
  # Exercise the real outer commit, including the callbacks that publish events.
  self.use_transactional_tests = false

  setup do
    @event_cursor = DomainEvent.maximum(:id)
    @stage_cursor = DealStageChange.maximum(:id).to_i
    @token = ApiToken.generate_for!(user: users(:owner), name: "Bulk", access_level: "read_write")
    @headers = { "Authorization" => "Bearer #{@token.plaintext_token}" }
  end

  teardown do
    @token&.destroy!
    DomainEvent.since(@event_cursor).delete_all
    DealStageChange.where("id > ?", @stage_cursor).delete_all
    ActiveRecord::Base.connection.execute("DELETE FROM search_entries")
  end

  test "winning and saving the same values again keeps just the win" do
    deal = deals(:renewal)
    bulk({ op: "win_deal", id: deal.id }, { op: "update", type: "deal", id: deal.id, fields: { name: deal.name } })

    assert_response :ok
    assert deal.reload.won?
    assert_equal [ "deal.won" ], DomainEvent.since(@event_cursor).pluck(:event_type)
  end

  test "winning then archiving publishes both snapshots in order" do
    deal = deals(:renewal)
    bulk({ op: "win_deal", id: deal.id }, { op: "archive", type: "deal", id: deal.id })

    assert_response :ok
    events = DomainEvent.since(@event_cursor).ordered
    assert_equal %w[deal.won deal.archived], events.pluck(:event_type)
    assert_nil events.first.payload["archived_at"]
    assert_predicate events.last.payload["archived_at"], :present?
  end

  test "each hop reaches the feed and webhook queue in order" do
    hook = Webhook.create!(name: "Stages", url: "https://hooks.example.com/stages", event_types: [ "deal.stage_changed" ])
    id = deals(:renewal).id
    bulk({ op: "move_deal", id: id, stage_key: "proposal" }, { op: "move_deal", id: id, stage_key: "negotiation" })
    assert_response :ok

    get "/api/v1/events", params: { since_id: @event_cursor.to_i }, headers: @headers
    assert_response :ok
    events = response.parsed_body.fetch("data")
    assert_equal %w[deal.stage_changed deal.stage_changed], events.pluck("event_type")
    assert_equal [ %w[qualified proposal proposal], %w[proposal negotiation negotiation] ],
      events.map { |event| event.fetch("payload").values_at("from_stage_key", "to_stage_key", "stage_key") }
    deliveries = hook.deliveries.order(:id)
    assert_equal events.pluck("id"), deliveries.pluck(:domain_event_id)
    assert_equal events.pluck("payload"), deliveries.map { |delivery| delivery.payload.fetch("data") }
  ensure
    hook&.destroy!
  end

  test "an atomic stage move and task completion publish both events once" do
    deal = deals(:renewal)
    task = tasks(:call_jordan)
    bulk({ op: "move_deal", id: deal.id, stage_key: "proposal" }, { op: "complete_task", id: task.id })

    assert_response :ok
    assert_equal "proposal", response.parsed_body.dig("results", 0, "data", "stage_key")
    assert_equal "proposal", deal.reload.stage.key
    assert_equal 1, DomainEvent.since(@event_cursor).where(event_type: "task.completed", subject_id: task.id).count
    events = DomainEvent.since(@event_cursor).where(event_type: "deal.stage_changed", subject_id: deal.id)
    assert_equal 1, events.count
    assert_equal %w[qualified proposal], events.sole.payload.values_at("from_stage_key", "to_stage_key")
  end

  test "moving a webhook lead's deal inside a transaction publishes both creation and stage change" do
    hook = InboundWebhook.create!(name: "Website", create_deal: true, default_owner: users(:owner))
    post inbound_hook_path(token: hook.token), as: :json, params: { name: "New Lead", email: "new@example.com" }
    assert_response :created
    id = response.parsed_body.fetch("deal_id")

    Deal.transaction do
      Rapport::Records.move_deal(id, stage: "qualified", actor: users(:owner))
      assert_empty DomainEvent.since(@event_cursor).where(event_type: "deal.stage_changed")
    end

    events = DomainEvent.since(@event_cursor).where(subject_type: "Deal", subject_id: id).ordered
    assert_equal %w[deal.created deal.stage_changed], events.pluck(:event_type)
    assert_equal %w[lead qualified], events.last.payload.values_at("from_stage_key", "to_stage_key")
  ensure
    hook&.deals&.destroy_all
    Contact.where(email: "new@example.com").destroy_all
    hook&.destroy!
  end

  test "a failed atomic request rolls back the move and emits nothing" do
    deal = deals(:renewal)
    assert_no_difference "DomainEvent.count" do
      bulk({ op: "move_deal", id: deal.id, stage_key: "proposal" }, { op: "invalid" })
      assert_response :unprocessable_content
    end
    assert_equal "qualified", deal.reload.stage.key
  end

  test "other atomic changes publish their corresponding events" do
    activities(:agent_note).pin!
    changes = [
      [ "update", contacts(:maya), { type: "contact", fields: { phone: "555-0181" } }, "contact.updated" ],
      [ "advance_deal", deals(:renewal), {}, "deal.stage_changed" ],
      [ "win_deal", deals(:renewal), {}, "deal.won" ],
      [ "lose_deal", deals(:long_deal), { reason: "Cancelled" }, "deal.lost" ],
      [ "reopen_deal", deals(:pilot), {}, "deal.reopened" ],
      [ "archive", contacts(:jordan), { type: "contact" }, "contact.archived" ],
      [ "restore", companies(:archived_company), { type: "company" }, "company.restored" ],
      [ "reopen_task", tasks(:kickoff), {}, "task.reopened" ],
      [ "reschedule_task", tasks(:send_quote), { due_on: "2027-05-01" }, "task.updated" ],
      [ "pin_activity", activities(:intro_call), {}, "activity.updated" ],
      [ "unpin_activity", activities(:agent_note), {}, "activity.updated" ]
    ]

    changes.each do |op, record, params, type|
      cursor = DomainEvent.maximum(:id)
      bulk({ op: op, id: record.id, **params })
      assert_response :ok
      assert_equal 1, DomainEvent.since(cursor).where(event_type: type, subject_id: record.id).count, op
    end
  end

  private
    def bulk(*operations)
      post "/api/v1/bulk", params: { atomic: true, operations: operations }, headers: @headers, as: :json
    end
end
