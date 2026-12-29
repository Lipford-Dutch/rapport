require "test_helper"

class InboundHooksConcurrencyTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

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
