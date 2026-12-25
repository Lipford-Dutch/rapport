require "test_helper"

# A webhook with automatic deals opens one deal per contact at a time: while a
# deal it opened is neither won nor lost, a resend or a second inquiry goes on
# the contact's timeline and opens nothing.
class InboundRepeatLeadDealsTest < ActionDispatch::IntegrationTest
  LEAD = { name: "Ada Lovelace", email: "ada@example.com", message: "Quote please" }.freeze

  setup { @hook = hook("Site form") }

  def hook(name, **attrs)
    InboundWebhook.create!(name: name, default_owner: users(:owner), default_pipeline: pipelines(:default), create_deal: true, **attrs)
  end

  def submit(payload, to: @hook, status: :ok)
    post inbound_hook_path(token: to.token), params: JSON.generate(payload), headers: { "CONTENT_TYPE" => "application/json" }
    assert_response status
    JSON.parse(response.body)
  end

  def ada = Contact.find_by!(email: "ada@example.com")

  test "the same payload twice opens one deal, and the reply names it both times" do
    first = submit(LEAD, status: :created)
    second = nil
    assert_no_difference([ "Contact.count", "Deal.count" ]) { second = submit(LEAD) }

    assert_equal first["deal_id"], second["deal_id"]
    assert_equal first.keys, second.keys
    assert_equal [ "accepted", "unchanged", first["contact_id"] ], second.values_at("status", "action", "contact_id")
    assert_equal 2, @hook.reload.received_count
  end

  test "a second inquiry while the deal is open opens none, and both messages are on a timeline" do
    first = submit(LEAD, status: :created)
    second = nil
    assert_no_difference("Deal.count") { second = submit(LEAD.merge(message: "Do you also deliver?")) }

    assert_equal first["deal_id"], second["deal_id"]
    entries = Activity.where(agent_name: "Inbound: Site form", system_entry: false).order(:id)
    assert_equal [ "Quote please", "Do you also deliver?" ], entries.map(&:body)
    assert_equal ada, entries.last.subject
  end

  test "a new inquiry after the deal is won or lost opens a new one, and a reopened deal counts again" do
    won = Deal.find(submit(LEAD, status: :created)["deal_id"])
    won.win!(by: users(:owner))
    lost = Deal.find(submit(LEAD)["deal_id"])
    assert_not_equal won, lost
    lost.lose!(reason: "No budget", by: users(:owner))

    third = submit(LEAD)["deal_id"]
    assert_equal 3, ada.deals.count
    Deal.find(third).lose!(reason: "No budget", by: users(:owner))
    won.reload.reopen!(by: users(:owner))
    assert_no_difference("Deal.count") { assert_equal won.id, submit(LEAD)["deal_id"] }
  end

  test "an archived deal does not count as open; restored, both stay and the reply names the newest" do
    archived = Deal.find(submit(LEAD, status: :created)["deal_id"])
    archived.archive!
    newer = nil
    assert_difference("Deal.count", 1) { newer = submit(LEAD)["deal_id"] }
    assert_not_equal archived.id, newer

    archived.restore!
    assert_no_difference("Deal.count") { assert_equal newer, submit(LEAD)["deal_id"] }
    assert_equal [ archived.id, newer ], ada.deals.open.active.order(:id).ids
  end

  test "an open deal made by hand or by another webhook does not count" do
    by_hand = contacts(:jordan).deals.create!(name: "By hand", owner: users(:owner), pipeline: pipelines(:default), stage: stages(:lead))
    lead = { email: contacts(:jordan).email, message: "Hello" }
    first = nil
    assert_difference("Deal.count", 1) { first = submit(lead)["deal_id"] }
    assert_not_equal by_hand.id, first

    assert_difference("Deal.count", 1) { assert_not_equal first, submit(lead, to: hook("Other form"))["deal_id"] }
    assert_no_difference("Deal.count") { assert_equal first, submit(lead)["deal_id"] }
  end

  test "a deal from before the source was recorded counts as not from this webhook" do
    old = submit(LEAD, status: :created)["deal_id"]
    Deal.where(id: old).update_all(inbound_webhook_id: nil)
    assert_difference("Deal.count", 1) { assert_not_equal old, submit(LEAD)["deal_id"] }
  end

  test "with automatic deals off no deal is opened or named, even beside an open one" do
    submit(LEAD, status: :created)
    @hook.update!(create_deal: false)
    assert_no_difference("Deal.count") { assert_nil submit(LEAD)["deal_id"] }
  end

  test "with automatic deals off a lead that names a deal opens one each time, as before" do
    @hook.update!(create_deal: false)
    submit(LEAD.merge(deal_name: "Annual plan"), status: :created)
    assert_difference("Deal.count", 1) { submit(LEAD.merge(deal_name: "Annual plan")) }
  end

  test "deleting a webhook leaves its deals, with no source" do
    deal = Deal.find(submit(LEAD, status: :created)["deal_id"])
    assert_equal @hook.id, deal.inbound_webhook_id
    @hook.destroy!
    assert_nil deal.reload.inbound_webhook_id
    deal.win!(by: users(:owner))
    assert deal.won?
  end

  test "deal values a repeat lead sent are kept on the timeline when they differ from the open deal" do
    asked = LEAD.merge(deal: { name: "Annual plan", value: "1200", expected_close_on: "2026-03-01", tags: [ "yearly" ] })
    deal = Deal.find(submit(asked, status: :created)["deal_id"])
    assert_equal "Quote please", Activity.find(submit(asked)["activity_id"]).body

    again = submit(LEAD.merge(message: "Bigger order", deal: { name: "Two-year plan", value: 2400, tags: %w[yearly rush] }))
    assert_equal deal.id, again["deal_id"]
    body = Activity.find(again["activity_id"]).body
    assert_includes body, "Bigger order"
    assert_includes body, "- Deal Annual plan: Name: Two-year plan (kept: Annual plan)"
    assert_includes body, "- Deal Annual plan: Value: 2400 (kept: 1200.00)"
    assert_includes body, "- Deal Annual plan: Tags: rush (not saved)"
    assert_not_includes body, "Expected close"
    assert_equal [ "Annual plan", 1200, %w[yearly] ], [ deal.reload.name, deal.value, deal.tag_names ]
  end
end
