require "test_helper"

# A public lead never takes over an existing contact or company by default:
# no match on a payload external_id, and the per-webhook setting decides what
# a match may change. What the sender submitted is kept on the timeline.
class InboundLeadMatchingTest < ActionDispatch::IntegrationTest
  setup do
    @jordan = contacts(:jordan)
    @maya = contacts(:maya)
  end

  def hook(policy)
    InboundWebhook.create!(name: "Site form", default_owner: users(:owner), on_existing_contact: policy, default_tags: %w[web-lead])
  end

  def submit(hook, payload)
    post inbound_hook_path(token: hook.token), params: JSON.generate(payload), headers: { "CONTENT_TYPE" => "application/json" }
    JSON.parse(response.body)
  end

  # Maya's external_id, Jordan's email: whatever the setting, the match is Jordan.
  def hostile_payload
    {
      external_id: @maya.external_id, email: @jordan.email,
      first_name: "Mallory", phone: "555-6666", title: "Attacker",
      notes: "Replaced notes", message: "Please call me back"
    }
  end

  test "new webhooks default to blanks only and refuse an unknown setting" do
    assert_equal "blanks", InboundWebhook.new.on_existing_contact
    assert_includes InboundWebhook.new(name: "x", on_existing_contact: "sometimes").tap(&:valid?).errors[:on_existing_contact], "is not included in the list"
  end

  test "never: the matched contact is left as it is and the submission is logged on its timeline" do
    before = @jordan.attributes.slice("first_name", "phone", "title", "notes", "company_id")
    maya_before = @maya.attributes

    assert_no_difference "Contact.count" do
      body = submit(hook("never"), hostile_payload)
      assert_response :ok
      assert_equal "unchanged", body["action"]
      assert_equal @jordan.id, body["contact_id"]
    end

    assert_equal before, @jordan.reload.attributes.slice(*before.keys)
    assert_equal maya_before.except("updated_at"), @maya.reload.attributes.except("updated_at")
    assert_not_includes @jordan.tag_names, "web-lead"

    entry = @jordan.activities.where(agent_name: "Inbound: Site form").sole
    assert_equal "Inbound: Site form", entry.agent_name
    assert_includes entry.body, "Please call me back"
    assert_includes entry.body, "555-6666"
    assert_includes entry.body, "Replaced notes"
    assert_includes entry.body, "Attacker"
  end

  test "blanks: only empty fields are filled; notes, company and tags already present stay" do
    @jordan.update_columns(title: nil)
    @jordan.tag_list = %w[vip]
    @jordan.save!

    body = submit(hook("blanks"), hostile_payload.merge(company: "Some Other Co"))
    assert_response :ok
    assert_equal "updated", body["action"]
    assert_equal @jordan.id, body["contact_id"]

    @jordan.reload
    assert_equal "Jordan", @jordan.first_name
    assert_equal "555-0141", @jordan.phone
    assert_equal "Prefers morning calls.", @jordan.notes
    assert_equal "Attacker", @jordan.title
    assert_equal companies(:northstar).id, @jordan.company_id
    assert_equal %w[vip web-lead], @jordan.tag_names.sort
    assert_equal "cont-maya", @maya.reload.external_id
    assert_equal "Maya", @maya.first_name

    entries = @jordan.activities.where(agent_name: "Inbound: Site form")
    assert_equal 1, entries.count
    assert_includes entries.first.body, "555-6666"
    assert_includes entries.first.body, "Please call me back"
  end

  test "overwrite: today's behaviour, matched by email only, with the old values on the timeline" do
    body = submit(hook("overwrite"), hostile_payload)
    assert_response :ok
    assert_equal "updated", body["action"]
    assert_equal @jordan.id, body["contact_id"]

    @jordan.reload
    assert_equal "Mallory", @jordan.first_name
    assert_equal "555-6666", @jordan.phone
    assert_equal "Replaced notes", @jordan.notes
    assert_equal "cont-jordan", @jordan.external_id
    assert_equal "Maya", @maya.reload.first_name

    entry = @jordan.activities.where(agent_name: "Inbound: Site form").sole
    assert_includes entry.body, "555-0141"
  end

  test "an external_id alone never finds a contact" do
    assert_difference "Contact.count", 1 do
      body = submit(hook("overwrite"), { external_id: @maya.external_id, first_name: "Eve", email: "eve@example.com" })
      assert_response :created
      assert_equal "created", body["action"]
      assert_nil Contact.find(body["contact_id"]).external_id
    end
    assert_equal "Maya", @maya.reload.first_name
  end

  test "a returning customer who resubmits the form keeps the team's notes and is told unchanged" do
    hook = hook("blanks")
    first = submit(hook, { name: "Rita Returning", email: "rita@example.com", phone: "555-1000", message: "First visit" })
    assert_equal "created", first["action"]
    contact = Contact.find(first["contact_id"])
    contact.update!(notes: "Team note: budget approved")

    again = submit(hook, { name: "Rita Returning", email: "RITA@example.com", phone: "555-1000", message: "Second visit" })
    assert_response :ok
    assert_equal "unchanged", again["action"]
    assert_equal contact.id, again["contact_id"]
    assert_equal "Team note: budget approved", contact.reload.notes
    assert_includes Activity.find(again["activity_id"]).body, "Second visit"
  end

  test "a company matched by name is protected by the same rule" do
    northstar = companies(:northstar)
    body = submit(hook("blanks"), {
      first_name: "Nia", email: "nia@example.com",
      company: { name: "northstar supply", website: "https://evil.example", phone: "555-9999", external_id: "comp-harbor", notes: "Overwritten" }
    })
    assert_response :created
    assert_equal northstar.id, body["company_id"]

    northstar.reload
    assert_equal "https://northstar.example", northstar.website
    assert_equal "555-0100", northstar.phone
    assert_equal "Primary regional supplier.", northstar.notes
    assert_equal "Harbor Books", companies(:harbor).reload.name

    entry = Contact.find(body["contact_id"]).activities.where(agent_name: "Inbound: Site form").sole
    assert_includes entry.body, "https://evil.example"
  end

  test "the setting is chosen on the inbound webhooks page" do
    sign_in_as users(:owner)
    get inbound_webhooks_path
    assert_select "select[name='inbound_webhook[on_existing_contact]'] option", 3
    assert_match "Fill blank fields only", response.body

    post inbound_webhooks_path, params: { inbound_webhook: { name: "Careful", on_existing_contact: "never" } }
    assert_response :created
    assert_equal "never", InboundWebhook.find_by!(name: "Careful").on_existing_contact
  end
end
