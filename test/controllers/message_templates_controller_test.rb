require "test_helper"

class MessageTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  test "member sees active templates with copy, edit and archive" do
    get templates_path
    assert_response :success
    assert_match "Introduction email", response.body
    assert_match "Follow-up check-in", response.body
    assert_select ".template-row__pack", text: "general pack"
    assert_select "input[type=search]#template-search"
    assert_select "select#template-kind option", text: "Call"
    assert_select "a.button--primary", text: /Add a template/
    assert_select "nav.view-tabs a[aria-current=page]", text: "Active"
    assert_select "button", text: /Copy/
    assert_select "a[href=?]", edit_template_path(message_templates(:intro_email))
    assert_select "form[action=?]", archive_template_path(message_templates(:intro_email))
  end

  test "archived tab lists only archived templates with restore" do
    message_templates(:follow_up).archive!

    get templates_path
    assert_no_match "Follow-up check-in", response.body

    get templates_path(archived: "1")
    assert_response :success
    assert_select "nav.view-tabs a[aria-current=page]", text: "Archived"
    assert_match "Follow-up check-in", response.body
    assert_no_match "Introduction email", response.body
    assert_select "form[action=?]", restore_template_path(message_templates(:follow_up))
  end

  test "new form lists the merge variables" do
    get new_template_path
    assert_response :success
    assert_select "form[action=?]", templates_path
    assert_select ".merge-variables code", text: "{{contact.first_name}}"
    assert_select ".merge-variables code", text: "{{deal.stage}}"
    assert_select ".merge-variables code", text: "{{user.email}}"
  end

  test "the form lists every variable by record, with the workspace's active custom fields" do
    get edit_template_path(message_templates(:intro_email))
    assert_response :success
    assert_select ".merge-variables__group[aria-label=?]", "Contact variables" do
      assert_select "button.merge-variable[data-merge-variables-token-param=?]", "{{contact.first_name}}", text: /First name/
      assert_select "button.merge-variable[data-merge-variables-token-param=?]", "{{contact.custom.account_tier}}", text: /Account tier/
      assert_select "button.merge-variable[data-merge-variables-token-param=?]", "{{contact.custom.legacy_code}}", count: 0
    end
    assert_select ".merge-variables__group[aria-label=?] button[data-merge-variables-token-param=?]", "Company variables", "{{company.custom.region}}"
    assert_select ".merge-variables__group[aria-label=?] button[data-merge-variables-token-param=?]", "Deal variables", "{{deal.custom.deal_priority}}"
    assert_select ".merge-variables__group[aria-label=?] button[data-merge-variables-token-param=?]", "You variables", "{{user.first_name}}"
    assert_select ".merge-variables__group[aria-label=?] button", "Business variables", count: 2
  end

  test "creates a template" do
    assert_difference -> { MessageTemplate.count }, 1 do
      post templates_path, params: { message_template: { name: "Quote sent", kind: "email", subject: "Your quote", body: "Hi {{contact.first_name}}" } }
    end
    template = MessageTemplate.order(:id).last
    assert_redirected_to templates_path
    assert_equal "quote_sent", template.key
    assert_equal "Your quote", template.subject
    assert_nil template.pack_name
  end

  test "create with errors re-renders the form" do
    assert_no_difference -> { MessageTemplate.count } do
      post templates_path, params: { message_template: { name: "", kind: "fax", body: "" } }
    end
    assert_response :unprocessable_entity
    assert_select "form[action=?]", templates_path
  end

  test "create ignores key and pack_name from the form" do
    post templates_path, params: { message_template: { name: "Sneaky", kind: "note", body: "x", key: "intro_email", pack_name: "general" } }
    template = MessageTemplate.order(:id).last
    assert_equal "sneaky", template.key
    assert_nil template.pack_name
  end

  test "edits a pack template, keeping its key" do
    template = message_templates(:intro_email)
    get edit_template_path(template)
    assert_response :success
    assert_select "form[action=?]", template_path(template)

    patch template_path(template), params: { message_template: { name: "Intro", body: "Hello {{contact.full_name}}" } }
    assert_redirected_to templates_path
    template.reload
    assert_equal "Intro", template.name
    assert_equal "Hello {{contact.full_name}}", template.body
    assert_equal "intro_email", template.key
    assert_equal "general", template.pack_name
  end

  test "update with errors re-renders edit" do
    patch template_path(message_templates(:intro_email)), params: { message_template: { body: "" } }
    assert_response :unprocessable_entity
  end

  test "archives and restores without deleting" do
    template = message_templates(:intro_email)
    assert_no_difference -> { MessageTemplate.count } do
      patch archive_template_path(template)
      assert_redirected_to templates_path
      assert template.reload.archived?

      patch restore_template_path(template)
      assert_redirected_to templates_path(archived: "1")
      refute template.reload.archived?
    end
  end

  test "there is no delete route" do
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("/templates/1", method: :delete)
    end
  end

  test "template text is escaped on the page" do
    template = message_templates(:intro_email)
    template.update!(name: "<b>bold</b>", body: "<script>alert(1)</script>")
    get templates_path
    assert_no_match "<script>alert(1)</script>", response.body
    assert_match "&lt;script&gt;alert(1)&lt;/script&gt;", response.body
    assert_no_match "<b>bold</b>", response.body
  end

  test "signed-out visitors are sent to sign in" do
    sign_out
    get templates_path
    assert_redirected_to new_session_path
  end
end
