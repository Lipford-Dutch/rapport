require "application_system_test_case"

class TypedFiltersAndColumnsTest < ApplicationSystemTestCase
  setup do
    CustomField.create!(record_type: "Deal", key: "verified", label: "Verified", field_type: "checkbox")
    Current.clear_custom_fields_cache
    deals(:renewal).update!(tag_list: "vip")

    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
  end

  test "the full saved view value placeholder fits beside the other controls" do
    visit new_saved_view_path(record_type: "Contact")
    input = find("[data-filter-value-input]")
    [ 1280, 1024, 980, 700, 390 ].each do |width|
      page.driver.browser.manage.window.resize_to(width, 900)
      # Measure the hint as text in the same input, including its datalist arrow.
      fits = input.evaluate_script(<<~JS)
        (() => {
          this.value = this.placeholder
          const fits = this.scrollWidth <= this.clientWidth
          this.value = ""
          return fits
        })()
      JS
      assert fits, "value placeholder clipped at #{width}px"
    end
  ensure
    page.driver.browser.manage.window.resize_to(1400, 900)
  end

  test "each typed filter value control works on the deals list and reads naturally" do
    visit deals_path

    # Date picker + natural date conditions (no "contains")
    find("summary", text: "Filter").click
    select "Expected close", from: "Field"
    within("details.menu[open]") do
      op_texts = all("select#add_filter_op option").map(&:text)
      assert_includes op_texts, "is before"
      assert_includes op_texts, "is after"
      assert_not_includes op_texts, "contains"
      select "is before", from: "Condition"
      date_input = find("input[type='date']#add_filter_value")
      execute_script("arguments[0].value = '2027-01-05'; arguments[0].dispatchEvent(new Event('change', { bubbles: true }))", date_input)
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Expected close is before Jan 5, 2027"

    # Relative date choice (@today+7)
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Expected close", from: "Field"
      select "is before", from: "Condition"
      find("select[aria-label='Relative date']").select("In 7 days")
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Expected close is before in 7 days"

    # Number box (no "contains")
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Value", from: "Field"
      assert_not_includes all("select#add_filter_op option").map(&:text), "contains"
      select "is greater than", from: "Condition"
      find("input[type='number']#add_filter_value").fill_in(with: "1000")
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Value is greater than 1000"

    # Owner select with "Me"
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Owner", from: "Field"
      select "Me", from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Owner is me"

    # Stage select (current pipeline)
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Stage", from: "Field"
      select stages(:proposal).name, from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Stage is #{stages(:proposal).name}"

    # Status select
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Status", from: "Field"
      select "Open", from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Status is open"

    # Pipeline select
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Pipeline", from: "Field"
      select pipelines(:default).name, from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Pipeline is #{pipelines(:default).name}"

    # Tag select
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Tag", from: "Field"
      select "vip", from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Tag is vip"

    # Select custom field
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Priority", from: "Field"
      select "High", from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Priority is High"

    # Checkbox custom field (Yes/No)
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Verified", from: "Field"
      select "Yes", from: "Value"
      click_button "Add filter"
    end
    assert_selector ".chip--filter", text: "Verified is Yes"

    # Text field + blank value refusal beside the field
    find("summary", text: "Filter").click
    within("details.menu[open]") do
      select "Name", from: "Field"
      select "contains", from: "Condition"
      click_button "Add filter"
    end
    assert_selector "details.menu[open] .field--error .hint--error[role='alert']", text: /enter a value/i
  end

  test "column chooser shows and hides built-in and custom columns and resets to default on all three lists" do
    # Contacts
    visit contacts_path
    find("details.menu", text: "Columns").find("summary").click
    within("details.menu[open]") do
      assert_selector "input[type='checkbox'][value='name'][disabled][checked]"
      uncheck "Title"
      check "Updated"
      check "Account tier"
      click_button "Apply"
    end
    assert_no_selector ".table thead th", text: /\ATitle\z/
    assert_selector ".table thead th", text: "Updated"
    assert_selector ".table thead th", text: "Account tier"

    find("details.menu", text: "Columns").find("summary").click
    within("details.menu[open]") { click_link "Reset to default" }
    assert_selector ".table thead th", text: "Title"
    assert_no_selector ".table thead th", text: /\AUpdated\z/

    # Companies
    visit companies_path
    find("details.menu", text: "Columns").find("summary").click
    within("details.menu[open]") do
      uncheck "Website"
      check "Address"
      check "Region"
      click_button "Apply"
    end
    assert_no_selector ".table thead th", text: /\AWebsite\z/
    assert_selector ".table thead th", text: "Address"
    assert_selector ".table thead th", text: "Region"

    find("details.menu", text: "Columns").find("summary").click
    within("details.menu[open]") { click_link "Reset to default" }
    assert_selector ".table thead th", text: "Website"
    assert_no_selector ".table thead th", text: /\AAddress\z/

    # Deals
    visit deals_path
    find("details.menu", text: "Columns").find("summary").click
    within("details.menu[open]") do
      uncheck "Owner"
      check "Status"
      check "Priority"
      click_button "Apply"
    end
    assert_no_selector ".table thead th", text: /\AOwner\z/
    assert_selector ".table thead th", text: "Status"
    assert_selector ".table thead th", text: "Priority"

    find("details.menu", text: "Columns").find("summary").click
    within("details.menu[open]") { click_link "Reset to default" }
    assert_selector ".table thead th", text: "Owner"
    assert_no_selector ".table thead th", text: /\AStatus\z/
  end

  test "saved view form uses typed filter rows, built-in and custom columns, and stays compact" do
    Rapport::Packs::Installer.install(Rails.root.join("packs/auto-dealer"), owner: users(:owner))

    visit new_saved_view_path(record_type: "Deal")
    fill_in "View name", with: "My compact view"

    row = first("[data-filter-row]")
    within(row) do
      select "Owner", from: "Field"
      select "Me", from: "Value"
    end

    uncheck "Tags"
    check "Status"

    page_height = page.evaluate_script("document.documentElement.scrollHeight")
    assert_operator page_height, :<, 1600, "Saved view form should stay compact (was #{page_height}px)"

    click_button "Save view"
    assert_text "Saved view created."
    assert_selector ".chip--filter", text: "Owner is me"
    assert_selector ".table thead th", text: "Status"
    assert_no_selector ".table thead th", text: /\ATags\z/
  end
end
