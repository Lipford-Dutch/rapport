require "test_helper"

# The merge variables added with the Business setting: the signed-in member's
# first name, the business, and custom fields by key, plus the list of what
# a rendered template left unfilled.
class TemplatesVariablesTest < ActiveSupport::TestCase
  Renderer = Rapport::Templates::Renderer

  setup do
    @user = users(:owner)
    @deal = deals(:renewal)
  end

  def render(text, record = @deal, user: @user)
    renderer = Renderer.new(Renderer.context_for(record, user: user))
    [ renderer.render(text), renderer.unfilled ]
  end

  test "the signed-in member's name, first name and email" do
    out, unfilled = render("{{user.name}}|{{user.first_name}}|{{user.email}}")
    assert_equal "Alex Rivera|Alex|owner@example.com", out
    assert_empty unfilled
  end

  test "the business name and phone come from the Business setting" do
    Rapport::Templates::Business.update(name: "Northside Outfitters", phone: "555-0199")
    out, unfilled = render("{{business.name}} · {{business.phone}}")
    assert_equal "Northside Outfitters · 555-0199", out
    assert_empty unfilled
  end

  test "an unset business renders empty and is reported" do
    out, unfilled = render("{{business.name}} · {{business.phone}}")
    assert_equal " · ", out
    assert_equal [ { variable: "business.name", reason: "empty" }, { variable: "business.phone", reason: "empty" } ], unfilled
  end

  test "custom fields of the deal, its contact and its company, by key" do
    out, = render("{{deal.custom.deal_priority}}|{{contact.custom.account_tier}}|{{contact.custom.priority_score}}|{{company.custom.region}}")
    assert_equal "High|Preferred|80|West", out
  end

  test "custom values are written as the app shows them" do
    CustomField.create!(record_type: "Deal", key: "list_price", label: "List price", field_type: "currency")
    CustomField.create!(record_type: "Deal", key: "trade_in", label: "Trade-in", field_type: "checkbox")
    CustomField.create!(record_type: "Deal", key: "extras", label: "Extras", field_type: "multi_select", options: %w[Mats Tint Rack])
    @deal.update!(custom_fields: { "list_price" => "31000", "trade_in" => "yes", "extras" => %w[Mats Rack] })
    contact = @deal.contact
    contact.update!(custom_fields: { "renewal_date" => "2027-03-01" })

    out, = render("{{deal.custom.list_price}}|{{deal.custom.trade_in}}|{{deal.custom.extras}}|{{contact.custom.renewal_date}}")
    assert_equal "$31,000.00|Yes|Mats, Rack|Mar 1, 2027", out

    Rapport::Money.code = "EUR"
    out, = render("{{deal.custom.list_price}}")
    assert_equal "31.000,00#{Rapport::Money::NBSP}€", out
  end

  test "an empty custom value renders empty and is reported" do
    out, unfilled = render("[{{contact.custom.referral_source}}]", deals(:spring_order))
    contact = deals(:spring_order).contact
    assert_nil contact.raw_custom_value("referral_source") if contact
    assert_equal "[]", out
    assert_equal [ { variable: "contact.custom.referral_source", reason: "empty" } ], unfilled
  end

  test "a custom field of a record the template has no record for is empty" do
    out, unfilled = render("{{deal.custom.deal_priority}}", contacts(:jordan))
    assert_equal "", out
    assert_equal [ { variable: "deal.custom.deal_priority", reason: "empty" } ], unfilled
  end

  test "a retired, unknown or other type's field key is left as written and reported" do
    text = "{{contact.custom.legacy_code}} {{deal.custom.nope}} {{deal.custom.region}} {{deal.custom.Deal_Priority}}"
    out, unfilled = render(text)
    assert_equal text, out
    assert_equal %w[contact.custom.legacy_code deal.custom.nope deal.custom.region deal.custom.Deal_Priority],
      unfilled.map { |u| u[:variable] }
    assert unfilled.all? { |u| u[:reason] == "unknown" }
  end

  test "unknown variables are reported once each, as written" do
    out, unfilled = render("{{store}} {{ store }} {{Store}} {{appointment-time}} {{}}")
    assert_equal "{{store}} {{ store }} {{Store}} {{appointment-time}} {{}}", out
    assert_equal [ "store", "Store", "appointment-time", "" ], unfilled.map { |u| u[:variable] }
  end

  test "square-bracket fill-ins in the template are reported, values are not" do
    contact = contacts(:jordan)
    contact.first_name = "[not a fill-in]"
    out, unfilled = render("Hi {{contact.first_name}}, see you at [appointment time] [Note] [x]", contact)
    assert_equal "Hi [not a fill-in], see you at [appointment time] [Note] [x]", out
    assert_equal [ { variable: "appointment time", reason: "fill_in" } ], unfilled
  end

  test "custom variables cannot reach anything but a field value" do
    attempts = %w[{{deal.custom.destroy}} {{deal.custom.custom_values}} {{deal.custom.id}} {{deal.send.name}} {{business.destroy_all}} {{user.password_digest}} {{user.custom.name}}]
    attempts.each do |text|
      out, unfilled = render(text)
      assert_equal text, out
      assert_equal "unknown", unfilled.first[:reason]
    end
    assert Deal.exists?(@deal.id)
  end

  test "the template's result carries the unfilled list" do
    template = MessageTemplate.new(subject: "For {{business.name}}", body: "Hi {{contact.first_name}}, {{store}}")
    rendered = template.render_for(@deal, user: @user)
    assert_equal [ { variable: "business.name", reason: "empty" }, { variable: "store", reason: "unknown" } ], rendered.unfilled
  end

  test "blanks are listed in the order the text has them, a fill-in apart from a variable of the same words" do
    _, unfilled = render("[store] {{store}} {{business.name}} [store] {{store}}")
    assert_equal [ { variable: "store", reason: "fill_in" }, { variable: "store", reason: "unknown" }, { variable: "business.name", reason: "empty" } ], unfilled
  end
end
