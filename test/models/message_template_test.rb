require "test_helper"

class MessageTemplateTest < ActiveSupport::TestCase
  test "a template made in the app gets a unique key from its name" do
    first = MessageTemplate.create!(name: "Thank you, visit!", kind: "email", body: "Thanks")
    second = MessageTemplate.create!(name: "Thank you, visit!", kind: "email", body: "Thanks again")
    numeric = MessageTemplate.create!(name: "30 day check", kind: "message", body: "Hi")

    assert_equal "thank_you_visit", first.key
    assert_equal "thank_you_visit_2", second.key
    assert_equal "template_30_day_check", numeric.key
    assert_nil first.pack_name
    refute first.from_pack?
  end

  test "archives and restores, never deleting" do
    template = message_templates(:intro_email)
    template.archive!
    assert template.archived?
    assert_includes MessageTemplate.archived, template
    assert_not_includes MessageTemplate.active, template

    template.restore!
    assert template.active?
    assert_includes MessageTemplate.active, template
  end

  test "validates kind, body and subject length" do
    template = MessageTemplate.new(name: "x", kind: "fax", body: "", subject: "s" * 201)
    refute template.valid?
    assert template.errors[:kind].any?
    assert template.errors[:body].any?
    assert template.errors[:subject].any?
  end

  test "render_for fills subject and body for a record" do
    template = MessageTemplate.create!(name: "Quote", kind: "email", subject: "Quote for {{company.name}}",
                                       body: "Hi {{contact.first_name}}, {{deal.name}} is at {{deal.stage}}.")
    deal = deals(:renewal)
    rendered = template.render_for(deal, user: users(:member))

    assert_equal "Quote for Northstar Supply", rendered.subject
    assert_equal "Hi Jordan, Northstar renewal is at #{deal.stage.name}.", rendered.body
    assert_equal "jordan@northstar.example", rendered.email
    assert_equal "555-0141", rendered.phone
  end

  test "render_for leaves subject nil when the template has none" do
    rendered = message_templates(:follow_up).render_for(contacts(:jordan), user: users(:owner))
    assert_nil rendered.subject
    assert_equal "Hi Jordan, checking back in on our proposal.", rendered.body
  end

  test "maps template kinds to activity kinds" do
    assert_equal "message", MessageTemplate.new(kind: "email").activity_kind
    assert_equal "message", MessageTemplate.new(kind: "message").activity_kind
    assert_equal "call", MessageTemplate.new(kind: "call").activity_kind
    assert_equal "note", MessageTemplate.new(kind: "note").activity_kind
    MessageTemplate::ACTIVITY_KINDS.each_value { |kind| assert_includes Activity::KINDS, kind }
  end
end
