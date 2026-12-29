require "test_helper"

class InboundHooksConcurrencyTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  test "a lead filling in both phones publishes both updates after commit" do
    hook = InboundWebhook.create!(name: "Website")
    company = Company.create!(name: "Summit Works")
    contact = Contact.create!(first_name: "Ada", email: "ada@summit.example", company: company)
    types = %w[company.updated contact.updated]
    outbound = Webhook.create!(name: "Updates", url: "https://hooks.example.com/updates", event_types: types)
    cursor = DomainEvent.maximum(:id)

    post inbound_hook_path(token: hook.token), as: :json, params: {
      email: contact.email, phone: "555-0123", company: { name: company.name, phone: "555-0124" }
    }

    assert_response :ok
    assert_equal "555-0123", contact.reload.phone
    assert_equal "555-0124", company.reload.phone
    events = DomainEvent.since(cursor).where(event_type: types).order(:event_type)
    assert_equal [ [ "company.updated", company.id ], [ "contact.updated", contact.id ] ], events.pluck(:event_type, :subject_id)
    assert_equal events.ids.sort, outbound.deliveries.pluck(:domain_event_id).sort
  ensure
    outbound&.destroy!
    contact&.destroy!
    company&.destroy!
    hook&.destroy!
  end

  test "a rejected contact rolls back the company created for the lead" do
    hook = InboundWebhook.create!(name: "Website")
    assert_no_difference [ "Company.count", "Contact.count", "DomainEvent.count" ] do
      post inbound_hook_path(token: hook.token), as: :json, params: { company: "Summit Works", email: "invalid" }
      assert_response :unprocessable_content
    end
  ensure
    hook&.destroy!
  end

  test "simultaneous deliveries for a new email share one contact and automatic deal" do
    hook = InboundWebhook.create!(name: "Website", create_deal: true, default_owner: users(:owner))
    email = "new-#{SecureRandom.hex(6)}@example.com"
    path = inbound_hook_path(token: hook.token)
    ready = Queue.new
    start = Queue.new
    requests = 2.times.map do
      Thread.new do
        client = ActionDispatch::Integration::Session.new(Rails.application)
        ready << true
        start.pop
        client.post path, params: { name: "New Lead", email: email }, as: :json
        client.response
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    responses = requests.map(&:value)

    assert_equal 1, Contact.where(email: email).count
    assert_equal 1, hook.deals.count
    assert_equal [ 200, 201 ], responses.map(&:status).sort
    responses.each do |response|
      assert_equal Contact.find_by!(email: email).id, response.parsed_body.fetch("contact_id")
      assert_equal hook.deals.sole.id, response.parsed_body.fetch("deal_id")
    end
    assert_equal 2, hook.reload.received_count
  ensure
    hook&.deals&.destroy_all
    Contact.where(email: email).destroy_all if email
    hook&.destroy!
  end
end
