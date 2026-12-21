require "test_helper"

# The inbound webhooks page offers a copy-and-paste form for a website, and
# that form, posted as a browser would, lands a lead.
class InboundWebhooksPageTest < ActionDispatch::IntegrationTest
  test "an unsigned webhook shows a website form that posts to its URL" do
    hook = InboundWebhook.create!(name: "Site form", default_owner: users(:owner))
    signed = InboundWebhook.create!(name: "Signed", default_owner: users(:owner)).tap { |h| h.enable_signing_secret! && h.save! }
    sign_in_as users(:owner)

    get inbound_webhooks_path
    assert_response :success
    snippet = css_select("##{ActionView::RecordIdentifier.dom_id(hook, :settings)} pre").text
    assert_includes snippet, %(<form action="#{inbound_hook_url(token: hook.token)}" method="post">)
    %w[name email phone message].each { |field| assert_includes snippet, %(name="#{field}") }
    assert_match "the visitor's browser shows rapport's short reply", response.body

    signed_section = css_select("##{ActionView::RecordIdentifier.dom_id(signed, :settings)}").text
    assert_includes signed_section, "A website form cannot sign its requests"
    assert_empty css_select("##{ActionView::RecordIdentifier.dom_id(signed, :settings)} pre")
  end

  test "the snippet's fields are the ones a lead is read from" do
    hook = InboundWebhook.create!(name: "Site form", default_owner: users(:owner))
    post inbound_hook_path(token: hook.token),
      params: { name: "Ada Lovelace", email: "ada@example.com", phone: "555-0123", message: "Quote please" },
      headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
    assert_response :created

    contact = Contact.find_by!(email: "ada@example.com")
    assert_equal [ "Ada", "Lovelace", "555-0123" ], [ contact.first_name, contact.last_name, contact.phone ]
    assert_equal [ "Quote please" ], contact.activities.pluck(:body)
  end
end
