require "test_helper"

class InboundHooksControllerTest < ActionDispatch::IntegrationTest
  test "owner-only UI manages inbound webhooks" do
    sign_in_as users(:member)
    get inbound_webhooks_path
    assert_response :forbidden

    sign_in_as users(:owner)
    assert_difference "InboundWebhook.count", 1 do
      post inbound_webhooks_path, params: {
        inbound_webhook: {
          name: "Website Form",
          default_tags_text: "web-lead, inbound",
          create_deal: true,
          create_activity: true
        },
        require_signature: "1"
      }
    end
    assert_response :created
    hook = InboundWebhook.order(:id).last
    assert hook.signing_secret.present?
    assert_includes response.body, hook.token
    assert_includes response.body, hook.signing_secret
  end

  test "POST /hooks/in/:token accepts JSON lead capture with company, deal, activity, and default tags" do
    hook = InboundWebhook.create!(
      name: "Web Lead",
      default_owner: users(:owner),
      default_pipeline: pipelines(:default),
      default_stage: stages(:lead),
      default_tags: %w[web-lead],
      create_deal: true,
      create_activity: true
    )

    payload = {
      name: "Grace Hopper",
      email: "grace@example.com",
      phone: "555-0199",
      company: { name: "Compiler Works", website: "https://compiler.example.com" },
      message: "Interested in annual plan",
      tags: [ "enterprise" ]
    }

    assert_difference [ "Contact.count", "Company.count", "Deal.count" ], 1 do
      post inbound_hook_path(token: hook.token),
        params: JSON.generate(payload),
        headers: { "CONTENT_TYPE" => "application/json" }
    end
    assert_response :created

    body = JSON.parse(response.body)
    assert_equal "accepted", body["status"]
    assert_equal "created", body["action"]
    assert body["contact_id"]
    assert body["company_id"]
    assert body["deal_id"]
    assert body["activity_id"]

    contact = Contact.find(body["contact_id"])
    assert_equal "Grace", contact.first_name
    assert_equal "Hopper", contact.last_name
    assert_equal %w[enterprise web-lead], contact.tag_names.sort
    assert_equal 1, hook.reload.received_count

    # Second submission with same email updates existing contact instead of duplicating
    assert_no_difference "Contact.count" do
      post inbound_hook_path(token: hook.token),
        params: JSON.generate({ email: "grace@example.com", title: "Rear Admiral" }),
        headers: { "CONTENT_TYPE" => "application/json" }
    end
    assert_response :ok
    assert_equal "Rear Admiral", contact.reload.title
  end

  test "POST /hooks/in/:token accepts application/x-www-form-urlencoded payloads" do
    hook = InboundWebhook.create!(name: "Form Capture", default_owner: users(:owner), create_activity: true)

    assert_difference "Contact.count", 1 do
      post inbound_hook_path(token: hook.token),
        params: "first_name=Alan&last_name=Turing&email=alan@example.com&message=Hello+from+form",
        headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
    end
    assert_response :created
    contact = Contact.find_by!(email: "alan@example.com")
    assert_equal "Alan", contact.first_name
    assert_equal 1, contact.activities.count
  end

  test "POST /hooks/in/:token enforces optional HMAC signature, size cap, malformed JSON, and active token" do
    hook = InboundWebhook.create!(name: "Signed Hook", default_owner: users(:owner))
    hook.enable_signing_secret!
    hook.save!

    raw = JSON.generate({ first_name: "Linus", email: "linus@example.com" })

    # Missing signature -> 401
    post inbound_hook_path(token: hook.token), params: raw, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :unauthorized

    # Wrong signature -> 401
    post inbound_hook_path(token: hook.token), params: raw, headers: {
      "CONTENT_TYPE" => "application/json",
      "X-Rapport-Signature-256" => "sha256=deadbeef"
    }
    assert_response :unauthorized

    # Valid signature -> 201
    ts = Time.now.to_i.to_s
    sig = Rapport::Webhooks::Signer.rapport_signature(secret: hook.signing_secret, timestamp: ts, body: raw)
    post inbound_hook_path(token: hook.token), params: raw, headers: {
      "CONTENT_TYPE" => "application/json",
      "X-Rapport-Timestamp" => ts,
      "X-Rapport-Signature-256" => sig
    }
    assert_response :created

    # Malformed JSON -> 400
    unsigned = InboundWebhook.create!(name: "Unsigned", default_owner: users(:owner))
    post inbound_hook_path(token: unsigned.token), params: "{not-json", headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :bad_request

    # Oversized payload (> 256 KB) -> 413
    huge = "x" * (InboundHooksController::MAX_PAYLOAD_BYTES + 100)
    post inbound_hook_path(token: unsigned.token), params: huge, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :content_too_large

    # Unknown token -> 404
    post inbound_hook_path(token: "inb_does_not_exist"), params: raw, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :not_found

    # Paused hook -> 404
    unsigned.update!(active: false)
    post inbound_hook_path(token: unsigned.token), params: raw, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :not_found
  end
end
