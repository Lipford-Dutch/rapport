require "application_system_test_case"

# The app at phone and tablet widths, and the desktop rail they fold.
class PhoneTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    page.driver.browser.manage.window.resize_to(390, 844)
  end

  teardown { page.driver.browser.manage.window.resize_to(1400, 900) }

  def assert_no_sideways_scroll
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth"), current_path
  end

  test "the closed drawer takes no focus; open, the page behind takes none" do
    visit contacts_path
    inert = ->(selector) { page.evaluate_script("document.querySelector('#{selector}').inert") }
    assert inert.call(".sidebar")
    find("button[aria-label='Open navigation']").click
    assert_selector ".sidebar.is-open"
    assert_not inert.call(".sidebar")
    assert inert.call("#main")
    assert page.evaluate_script("document.querySelector('.sidebar').contains(document.activeElement)")
    find("body").send_keys(:escape)
    assert_no_selector ".sidebar.is-open"
    assert inert.call(".sidebar")
    assert_not inert.call("#main")

    page.driver.browser.manage.window.resize_to(1400, 900)
    assert_selector ".sidebar:not([inert])"
    within(".sidebar") { click_link "Deals" }
    assert_selector "h1", text: "Deals"
  end

  test "a record's details fold above the composer" do
    visit deal_path(deals(:renewal))
    assert_no_selector ".detail-rail .facts"
    find(".detail-rail__toggle", text: /Details.*\$4,200\.00/m).click
    assert_selector ".detail-rail .facts", text: "Value"
    assert_selector ".detail-rail__toggle[aria-expanded='true']"
    assert_no_sideways_scroll
  end

  test "lists are two lines a record, with a sort control" do
    contacts(:jordan).update!(title: "Vice president of a rather long department name")
    [ contacts_path, companies_path, deals_path, needs_attention_path(owner: "team"), tasks_path, account_path, users_path ].each do |path|
      visit path
      assert_no_sideways_scroll
    end
    visit contacts_path
    row = find("tr.table__row--clickable", text: "Jordan Ellis")
    assert_operator row.native.size.height, :<=, 72
    select "Company", from: "Sort by"
    assert_current_path(/sort=company/)
    assert_select "Sort by", selected: "Company"
  end

  test "a card's move menu in the board's first column is not clipped" do
    page.driver.browser.manage.window.resize_to(1400, 900)
    deals(:renewal).update!(stage: stages(:lead))
    visit deal_board_path
    find("button[aria-label='Move Northstar renewal']").click
    # Placed in the frame after it opens, which a busy machine can be slow to draw.
    popover = find("#move_deal_301[data-placed]")
    left_of_board, below_button = page.evaluate_script(<<~JS, popover)
      (() => {
        const box = arguments[0].getBoundingClientRect()
        const button = document.querySelector("button[popovertarget=move_deal_301]").getBoundingClientRect()
        return [ arguments[0].contains(document.elementFromPoint(box.left + 6, box.top + 6)), Math.abs(box.top - button.bottom) < 12 ]
      })()
    JS
    assert left_of_board, "its left edge is drawn"
    assert below_button, "it sits under its button"
    find("body").send_keys(:escape)
    assert_no_selector "#move_deal_301"
  end

  test "on a desktop the rail scrolls by itself and is never taller than the window" do
    page.driver.browser.manage.window.resize_to(1400, 500)
    12.times { |n| CustomField.create!(record_type: "Contact", key: "extra_#{n}", label: "Extra #{n}", field_type: "text") }
    contacts(:jordan).update!(custom_values: 12.times.to_h { |n| [ "extra_#{n}", "value" ] })
    visit contact_path(contacts(:jordan))
    rail = "document.querySelector('.detail-rail')"
    assert_selector ".detail-rail .facts", text: "Extra 1"
    assert_operator page.evaluate_script("#{rail}.getBoundingClientRect().height"), :<=, page.evaluate_script("window.innerHeight")
    assert_operator page.evaluate_script("#{rail}.scrollHeight"), :>, page.evaluate_script("#{rail}.clientHeight")
    assert_equal 0, page.evaluate_script("#{rail}.scrollWidth - #{rail}.clientWidth")
  end
end
