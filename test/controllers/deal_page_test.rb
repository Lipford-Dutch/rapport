require "test_helper"

# The deal page and the record forms (#116).
class DealPageTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "the lost reason suggests the reasons used in the deal's pipeline" do
    get deal_path(deals(:renewal))
    assert_select "#stage_bar input[name='lost_reason'][required][list='deal-lost-reasons']"
    assert_select "#stage_bar datalist#deal-lost-reasons option[value='Chose another supplier']"
  end

  test "the record's notes field is About this contact, apart from a logged Note" do
    contact = contacts(:maya)
    contact.update!(notes: nil)
    get contact_path(contact)
    assert_select "a.notes-add", text: /About this contact/
    assert_select ".segmented label", text: "Note"

    contact.update!(notes: "Prefers mornings")
    get contact_path(contact)
    assert_select "h2.fact-group__title", "About this contact"
    get edit_contact_path(contact)
    assert_select "label[for='contact_notes']", "About this contact"

    companies(:northstar).update!(notes: nil)
    get company_path(companies(:northstar))
    assert_select "a.notes-add", text: /About this company/
  end

  test "the primary buttons say Add and Save in sentence case" do
    get new_deal_path
    assert_select "input[type='submit'][value='Add deal']"
    get edit_deal_path(deals(:renewal))
    assert_select "input[type='submit'][value='Save deal']"
    get new_contact_path
    assert_select "input[type='submit'][value='Add contact']"
    get edit_contact_path(contacts(:maya))
    assert_select "input[type='submit'][value='Save contact']"
    get new_company_path
    assert_select "input[type='submit'][value='Add company']"
    get edit_company_path(companies(:northstar))
    assert_select "input[type='submit'][value='Save company']"
  end

  test "another pack's field group starts folded on a deal form, and opens once it holds a value" do
    pipelines(:long).update!(pack_name: "trade")
    CustomField.create!(record_type: "Deal", key: "trade_unit", label: "Unit", field_type: "text", group_name: "Trade", pack_name: "trade", position: 5)
    CustomField.create!(record_type: "Deal", key: "trade_note", label: "Trade note", field_type: "text", group_name: "Trade", pack_name: "trade", position: 6)

    get new_deal_path
    assert_select "details.form-section--fold:not([open]) summary", text: /Trade\s*2 fields/
    assert_select "details.form-section--fold input[name='deal[custom_fields][trade_unit]']"
    assert_select "details.form-section--fold", text: /Priority/, count: 0

    get new_deal_path(pipeline: "long")
    assert_select "details.form-section--fold", 0, "the pack that owns the pipeline shows its groups open"

    deal = deals(:renewal)
    deal.update!(custom_fields: { "trade_unit" => "A-1" })
    get edit_deal_path(deal)
    assert_select "details.form-section--fold[open]", text: /Trade/
  end

  test "the composer lists the chosen kind's templates first and the rest under Other templates" do
    MessageTemplate.create!(name: "Call script", kind: "call", body: "Hi")
    MessageTemplate.create!(name: "Note to self", kind: "note", body: "Hi")
    get deal_path(deals(:renewal))
    assert_select ".composer__templates [data-template-picker-target='matching'] .menu__item", 1 do
      assert_select ".composer__template-name", "Note to self"
    end
    assert_select ".composer__templates [data-template-picker-target='others']" do
      assert_select ".menu__heading", "Other templates"
      assert_select ".menu__item[data-kind='call']", text: /Call script/
      assert_select ".menu__item[data-kind='message']", 2
    end
    assert_select ".composer__template-search", 0, "no search for a handful"

    6.times { |i| MessageTemplate.create!(name: "Extra #{i}", kind: "email", body: "Hi") }
    get deal_path(deals(:renewal))
    assert_select "input[type='search'].composer__template-search"
  end
end
