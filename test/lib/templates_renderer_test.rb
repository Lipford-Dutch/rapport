require "test_helper"

class TemplatesRendererTest < ActiveSupport::TestCase
  Renderer = Rapport::Templates::Renderer

  setup do
    @user = users(:owner)
  end

  test "fills every contact, company, deal and user variable from a deal" do
    deal = deals(:renewal)
    text = Renderer.variable_names.map { |name| "#{name}={{#{name}}}" }.join("\n")
    out = Renderer.render(text, Renderer.context_for(deal, user: @user))

    assert_includes out, "contact.first_name=Jordan"
    assert_includes out, "contact.last_name=Ellis"
    assert_includes out, "contact.full_name=Jordan Ellis"
    assert_includes out, "contact.email=jordan@northstar.example"
    assert_includes out, "contact.phone=555-0141"
    assert_includes out, "contact.title=Operations Manager"
    assert_includes out, "company.name=Northstar Supply"
    assert_includes out, "company.website=https://northstar.example"
    assert_includes out, "company.phone=555-0100"
    assert_includes out, "deal.name=Northstar renewal"
    assert_includes out, "deal.value=$4,200.00"
    assert_includes out, "deal.stage=#{deal.stage.name}"
    assert_includes out, "user.name=Alex Rivera"
    assert_includes out, "user.email=owner@example.com"
  end

  test "a contact brings its company; deal variables are blank" do
    out = Renderer.render("{{company.name}}|{{deal.name}}|{{deal.value}}|{{ contact.first_name }}",
                          Renderer.context_for(contacts(:jordan), user: @user))
    assert_equal "Northstar Supply|||Jordan", out
  end

  test "a company has no contact; missing values render empty" do
    out = Renderer.render("Hi {{contact.first_name}}, {{company.name}}", Renderer.context_for(companies(:northstar)))
    assert_equal "Hi , Northstar Supply", out
  end

  test "a missing attribute renders empty, not nil text" do
    contact = contacts(:jordan)
    contact.phone = nil
    contact.title = nil
    assert_equal "[][]", Renderer.render("[{{contact.phone}}][{{contact.title}}]", Renderer.context_for(contact))
  end

  test "unknown variables are left as written" do
    out = Renderer.render("{{appointment_time}} {{contact.ssn}} {{ deal.owner }} {{}}", Renderer.context_for(deals(:renewal)))
    assert_equal "{{appointment_time}} {{contact.ssn}} {{ deal.owner }} {{}}", out
  end

  test "older single-word names still fill in" do
    out = Renderer.render("Hi {{contact_name}}, {{user_name}}", Renderer.context_for(contacts(:jordan), user: @user))
    assert_equal "Hi Jordan, Alex Rivera", out
  end

  test "templates cannot run code" do
    contact = contacts(:jordan)
    attempts = [
      "{{contact.destroy}}", "{{contact.delete}}", "{{contact.instance_eval}}", "{{contact.class}}",
      "<%= Contact.delete_all %>", "{{ `id` }}", "\#{Contact.delete_all}", "{{contact.send}}", "{{user.password_digest}}"
    ]
    attempts.each do |text|
      assert_equal text, Renderer.render(text, Renderer.context_for(contact, user: @user))
    end
    assert Contact.exists?(contact.id)
    assert Contact.count.positive?
  end

  test "values are inserted once, never expanded again, and not escaped here" do
    contact = contacts(:jordan)
    contact.first_name = "{{user.email}} <script>alert(1)</script>"
    out = Renderer.render("Hi {{contact.first_name}}", Renderer.context_for(contact, user: @user))
    assert_equal "Hi {{user.email}} <script>alert(1)</script>", out
    refute out.html_safe?
  end

  test "nil text renders as an empty string" do
    assert_equal "", Renderer.render(nil, Renderer.context_for(nil))
  end

  test "deal.value is written in the workspace currency" do
    Rapport::Money.code = "GBP"
    out = Renderer.render("{{deal.value}}", Renderer.context_for(deals(:renewal), user: @user))
    assert_equal "£4,200.00", out
  end
end
