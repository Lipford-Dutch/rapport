require "application_system_test_case"

class PacksAndSavedViewsTest < ApplicationSystemTestCase
  setup do
    InstalledPack.delete_all
    visit new_session_path
    fill_in "Email address", with: users(:owner).email_address
    fill_in "Password", with: "password123"
    click_button "Sign in"
    assert_selector "h1", text: "Contacts"
  end

  test "owner previews and installs pack, uses saved views and templates" do
    visit packs_path
    assert_text "Available packs"
    find("summary", text: "Preview what this pack adds").click
    assert_text "Sales pipeline"
    assert_text "Lead → Qualified → Proposal → Negotiation"

    check "Load sample data"
    click_button "Install pack"
    assert_text "Installed general 1.0.0."
    assert_selector ".sidebar__pack", text: /general.*v1\.0\.0/m

    # Saved view tab and filter chip on Contacts
    visit contacts_path
    within(".view-tabs") { click_link "Referrals" }
    assert_text "From general pack"
    assert_text "Source is Referral"
    assert_text "Clara Benson"

    # Templates page
    visit templates_path
    assert_text "Introduction email"
    assert_button "Copy"
  end
end
