require "application_system_test_case"

class PacksAndSavedViewsTest < ApplicationSystemTestCase
  setup do
    InstalledPack.delete_all
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Today"
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "owner previews and installs pack, uses saved views and templates" do
    visit packs_path
    assert_text "Available packs"
    within(find("article.pack", text: "Plain sales pipeline")) do
      summary = find("summary", text: "Preview what this pack adds")
      scroll_to(summary, align: :center)
      summary.click
      assert_text "Sales pipeline"
      assert_text "Lead → Qualified → Proposal → Negotiation"

      check "Load sample data"
      click_button "Install pack"
    end
    assert_text "Installed general 1.3.0."
    assert_selector "a.sidebar__pack[href='#{packs_path}']", text: "general"
    assert_no_selector ".sidebar__pack-version"
    assert_selector ".sidebar__brand .sidebar__version", text: "v#{Rapport::VERSION}"

    # Saved view tab and filter chip on Contacts
    visit contacts_path
    open_saved_view "Referrals"
    assert_text "From general pack"
    assert_text "Source is Referral"
    assert_text "Clara Benson"

    # Templates page
    visit templates_path
    assert_text "Introduction email"
    assert_button "Copy"
  end

  test "adding two filters on contacts list, saving view, reopening shows both chips, and editing a two-filter pack view keeps both filters" do
    Rapport::Packs::Installer.install(Rails.root.join("packs/general"), sample: true, owner: users(:owner))

    visit contacts_path

    # Add first filter: Source is Referral
    find("summary", text: "Filter").click
    select "Source", from: "Field"
    select "is", from: "Condition"
    fill_in "Value", with: "Referral"
    click_button "Add filter"
    assert_selector ".chip--filter", text: "Source is Referral"

    # Add second filter: Tag is vip (adds to set rather than replacing)
    find("summary", text: "Filter").click
    select "Tag", from: "Field"
    select "is", from: "Condition"
    fill_in "Value", with: "vip"
    click_button "Add filter"
    assert_selector ".chip--filter", text: "Source is Referral"
    assert_selector ".chip--filter", text: "Tag is vip"

    # Save view and reopen from sidebar/tabs
    click_link "Save view"
    fill_in "View name", with: "VIP referrals"
    click_button "Save view"
    assert_text "Saved view created."

    visit contacts_path
    open_saved_view "VIP referrals"
    assert_selector ".chip--filter", text: "Source is Referral"
    assert_selector ".chip--filter", text: "Tag is vip"
    assert_text "Clara Benson"

    # Edit a two-filter pack view (High value on Deals), changing only its name
    visit deals_path
    open_saved_view "High value"
    assert_selector ".chip--filter", text: "Status is open"
    assert_selector ".chip--filter", text: /Value is greater than/

    click_link "Edit view"
    fill_in "View name", with: "Top deals"
    click_button "Update view"
    assert_text "Saved view updated."
    assert_selector ".chip--filter", text: "Status is open"
    assert_selector ".chip--filter", text: /Value is greater than/
  end

  test "the sidebar's saved views fold and remember it, and each view's menu duplicates and deletes" do
    Rapport::Packs::Installer.install(Rails.root.join("packs/general"), owner: users(:owner))
    visit contacts_path
    page.execute_script("window.localStorage.clear()")
    visit contacts_path

    # Six views: folded by default.
    assert_selector "details.sidebar-disclosure:not([open])"
    within(".sidebar-disclosure__head") { assert_text "Saved views" }
    find(".sidebar-disclosure__head").click
    assert_selector ".sidebar-views__type", text: "Deals"

    # The choice survives a visit to another page.
    visit companies_path
    assert_selector "details.sidebar-disclosure[open]"
    find(".sidebar-disclosure__head").click
    assert_selector "details.sidebar-disclosure:not([open])"
    visit deals_path
    assert_selector "details.sidebar-disclosure:not([open])"
    find(".sidebar-disclosure__head").click

    # Duplicate from the menu.
    row = find(".sidebar-view", text: "High value")
    row.hover
    row.find("summary[aria-label='Actions for High value']").click
    within(row) { click_button "Duplicate" }
    assert_text "Duplicated as High value (copy)."
    assert_field "View name", with: "High value (copy)"

    # Delete the copy from its menu, after confirming.
    row = find(".sidebar-view", text: "High value (copy)")
    row.hover
    row.find("summary[aria-label='Actions for High value (copy)']").click
    accept_confirm { within(row) { click_button "Delete" } }
    assert_text "Deleted the view High value (copy)."
    assert_no_selector ".sidebar-view", text: "High value (copy)"
  ensure
    page.execute_script("window.localStorage.clear()") rescue nil
  end

  test "a private view can be promoted to the team menu" do
    click_link "Save view"
    assert_unchecked_field "Save for everyone"
    fill_in "View name", with: "Follow up"
    click_button "Save view"
    assert_text "Saved view created."
    find(".view-switcher__menu > summary").click
    assert_selector ".view-switcher__menu", text: /My views.*Follow up.*Team views/m
    find(".view-switcher__menu > summary").click
    click_link "Edit view"
    check "Save for everyone"
    click_button "Update view"
    assert_text "Saved view updated."
    find(".view-switcher__menu > summary").click
    assert_selector ".view-switcher__menu", text: /Team views.*Follow up/m
    assert_no_text "My views"
  end
end
