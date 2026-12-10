require "test_helper"

# The order and ergonomics of a contact, company and deal page.
class RecordPagesTest < ActionDispatch::IntegrationTest
  setup { sign_in_as(users(:owner)) }

  test "the composer leads, then tasks, the timeline, and files last" do
    { deals(:renewal) => "deal_301", contacts(:jordan) => "contact_201", companies(:northstar) => "company_101" }.each do |record, id|
      get polymorphic_path(record)
      html = css_select(".detail-main").to_s
      order = [ "composer_#{id}", "tasks_#{id}", "timeline_#{id}", "files_heading_#{id}" ].map { |part| html.index(%(id="#{part}")) }
      assert_equal order.compact.sort, order, record.class.name
      assert_operator html.index('id="stage_bar"'), :<, order.first if record.is_a?(Deal)
    end
  end

  test "a deal's status and stage are told apart" do
    get deal_path(deals(:renewal))
    assert_select "dt:contains('Status') + dd", "Open"
    assert_select "dt:contains('Stage') + dd", "Qualified"
  end

  test "core phone numbers dial" do
    contacts(:jordan).update!(phone: "(555) 010-0100 ext. 12")
    get contact_path(contacts(:jordan))
    assert_select ".facts a[href='tel:5550100100;ext=12']", "(555) 010-0100 ext. 12"
    companies(:northstar).update!(phone: "+1 555 010 0199")
    get company_path(companies(:northstar))
    assert_select ".facts a[href='tel:+15550100199']"
    assert_select "td[data-label='Phone'] a[href='tel:5550100100;ext=12']"
  end

  test "empty custom fields fold behind one line; the rest, and dates with their year, stay" do
    CustomField.where(record_type: "Contact").delete_all
    %w[text date multi_select].each_with_index do |type, i|
      CustomField.create!(record_type: "Contact", key: "f_#{type}", label: "F #{type}", field_type: type, options: (type == "multi_select" ? %w[A] : []), position: i)
    end
    contacts(:jordan).update!(custom_values: { "f_date" => "#{Date.current.year}-08-20", "f_multi_select" => [] })
    get contact_path(contacts(:jordan))
    assert_select "details.empty-fields:not([open]) .empty-fields__show", "Show 2 empty fields"
    assert_select "details.empty-fields dt", 2
    assert_select "details.fact-group > .facts time", "Aug 20, #{Date.current.year}"
  end

  test "reinstalling a pack does not offer to change the main pipeline by default" do
    get packs_path
    assert_select "#primary_general:not([checked])"
    assert_select "#primary_auto-dealer[checked]"
  end

  test "list pages offer sorting where the headers are hidden" do
    get contacts_path(sort: "company", dir: "desc", tag: "vip")
    assert_select "form.sort-picker" do
      assert_select "option[value=company][selected]"
      assert_select "input[name=tag][value=vip]"
      assert_select "a[href*='dir=asc']", "Descending"
    end
  end
end
