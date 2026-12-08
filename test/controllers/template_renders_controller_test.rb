require "test_helper"

class TemplateRendersControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
    @template = MessageTemplate.create!(
      name: "Quote", kind: "email", subject: "Quote for {{company.name}}",
      body: "Hi {{contact.first_name}},\n{{deal.name}} is {{deal.value}}.\n{{user.name}}"
    )
  end

  test "renders a template for a deal inside the composer frame" do
    deal = deals(:renewal)
    get deal_message_template_path(deal, @template), headers: { "Turbo-Frame" => "template_preview_deal_#{deal.id}" }
    assert_response :success

    assert_select "turbo-frame#template_preview_deal_#{deal.id}"
    assert_select "pre[data-template-body]", text: "Hi Jordan,\nNorthstar renewal is $4,200.00.\nSam Chen"
    assert_select ".template-preview__subject", text: /Quote for Northstar Supply/
    assert_select "button[data-action='template-picker#insert'][data-template-picker-kind-param=message]"
    assert_select "button[data-action='copy#copy']"
  end

  test "offers mail and sms links filled for the contact" do
    contact = contacts(:jordan)
    get contact_message_template_path(contact, @template), headers: { "Turbo-Frame" => "template_preview_contact_#{contact.id}" }
    assert_response :success

    mail = css_select("a").find { |a| a.text.include?("Open in Mail") }
    sms = css_select("a").find { |a| a.text.include?("Open in SMS") }
    assert mail, "expected an Open in Mail link"
    assert sms, "expected an Open in SMS link"
    assert_equal "mailto:jordan@northstar.example?subject=Quote%20for%20Northstar%20Supply&body=Hi%20Jordan%2C%0A%20is%20.%0ASam%20Chen", mail["href"]
    assert_equal "sms:5550141?body=Hi%20Jordan%2C%0A%20is%20.%0ASam%20Chen", sms["href"]
  end

  test "a company page has no contact, so no mail or sms link" do
    company = companies(:northstar)
    get company_message_template_path(company, @template)
    assert_response :success
    assert_select "pre[data-template-body]", text: "Hi ,\n is .\nSam Chen"
    assert_no_match "Open in Mail", response.body
    assert_no_match "Open in SMS", response.body
  end

  test "outside a frame there is no insert button" do
    get contact_message_template_path(contacts(:jordan), @template)
    assert_response :success
    assert_select "button[data-action='template-picker#insert']", count: 0
  end

  test "record values are escaped, never run" do
    contact = contacts(:jordan)
    contact.update_columns(first_name: %(<img src=x onerror="alert(1)">), email: "bad\"@x.example?cc=evil@x.example")
    get contact_message_template_path(contact, @template)
    assert_response :success
    assert_no_match %(<img src=x onerror), response.body
    assert_match "&lt;img src=x onerror=&quot;alert(1)&quot;&gt;", response.body
    assert_no_match "Open in Mail", response.body
  end

  test "an email address with query characters cannot add mail headers" do
    contact = contacts(:jordan)
    contact.update_columns(email: "a&cc=evil@x.example")
    get contact_message_template_path(contact, @template)
    mail = css_select("a").find { |a| a.text.include?("Open in Mail") }
    assert mail
    assert mail["href"].start_with?("mailto:a%26cc%3Devil@x.example?subject=")
  end

  test "archived templates cannot be rendered" do
    @template.archive!
    get contact_message_template_path(contacts(:jordan), @template)
    assert_response :not_found
  end

  test "an unknown record is not found" do
    get contact_message_template_path(contact_id: 999_999, id: @template.id)
    assert_response :not_found
  end

  test "composer shows the template picker only with active templates" do
    contact = contacts(:jordan)
    get contact_path(contact)
    assert_select "details.composer__templates summary", text: /Use template/
    assert_select "details.composer__templates a[href=?]", contact_message_template_path(contact, @template)
    assert_select "turbo-frame#template_preview_contact_#{contact.id}"

    MessageTemplate.active.find_each(&:archive!)
    get contact_path(contact)
    assert_select "details.composer__templates", count: 0
  end

  test "composer on deal and company pages has the picker" do
    get deal_path(deals(:renewal))
    assert_select "details.composer__templates a[href=?]", deal_message_template_path(deals(:renewal), @template)
    get company_path(companies(:northstar))
    assert_select "details.composer__templates a[href=?]", company_message_template_path(companies(:northstar), @template)
  end
end
