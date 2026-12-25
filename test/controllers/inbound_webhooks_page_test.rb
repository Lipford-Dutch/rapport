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

  test "the settings of an existing webhook offer automatic deals and the pipeline, worded as on the new form" do
    hook = InboundWebhook.create!(name: "Site form", create_deal: true, default_pipeline: pipelines(:long))
    sign_in_as users(:owner)
    get inbound_webhooks_path

    settings = "##{ActionView::RecordIdentifier.dom_id(hook, :settings)}"
    [ settings, "#add-inbound-webhook" ].each do |form|
      assert_select "#{form} label", text: "Also create a deal for each lead"
      assert_select "#{form} label", text: "Default pipeline (for deals)"
      assert_select "#{form} select[name='inbound_webhook[default_pipeline_id]'] option[value='']", text: "Primary pipeline"
    end
    assert_select "#{settings} input[type=checkbox][name='inbound_webhook[create_deal]'][checked]"
    assert_select "#{settings} select[name='inbound_webhook[default_pipeline_id]'] option[selected]", text: "Long pipeline"
    assert_select "##{ActionView::RecordIdentifier.dom_id(hook)} [data-label='Automatic deals']", text: "On"
  end

  test "saving other settings keeps a default pipeline that has been archived" do
    deals(:long_deal).win!(by: users(:owner))
    pipelines(:long).archive!
    InboundWebhook.create!(name: "Site form", default_pipeline: pipelines(:long))
    sign_in_as users(:owner)
    get inbound_webhooks_path
    assert_select "details select[name='inbound_webhook[default_pipeline_id]'] option[selected]", text: "Long pipeline"
  end

  test "only an owner may switch automatic deals" do
    hook = InboundWebhook.create!(name: "Site form")
    change = { inbound_webhook: { create_deal: "1", default_pipeline_id: pipelines(:long).id } }

    sign_in_as users(:member)
    patch inbound_webhook_path(hook), params: change
    assert_response :forbidden
    assert_not hook.reload.create_deal?

    sign_in_as users(:owner)
    patch inbound_webhook_path(hook), params: change
    assert_redirected_to inbound_webhooks_path
    assert hook.reload.create_deal?
    assert_equal pipelines(:long), hook.default_pipeline
  end
end
