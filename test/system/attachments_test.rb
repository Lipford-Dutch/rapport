require "application_system_test_case"

class AttachmentsTest < ApplicationSystemTestCase
  setup do
    sign_in users(:owner)
    visit contacts_path
    assert_selector "h1", text: "Contacts"
  end

  test "a new company shows a punctuation-free monogram, then a logo chosen with a live preview" do
    visit new_company_path
    fill_in "Name", with: "Alder & Pine Studio"
    click_button "Add company"
    assert_selector "h1", text: "Alder & Pine Studio"
    assert_selector ".page-heading .avatar--company", text: "AP"

    click_link "Edit"
    assert_no_selector "[data-avatar-preview-target=preview] img[src^='blob:']", visible: :all
    attach_file "Logo", file_fixture("logo.png"), make_visible: true
    assert_selector "[data-avatar-preview-target=preview] img[src^='blob:']"
    click_button "Save company"

    assert_text "Company updated."
    # The 96px variant, served from the signed-in route, has loaded.
    assert_selector(".page-heading .avatar--company.avatar--image img.avatar__image") do |img|
      img.evaluate_script("this.complete && this.naturalWidth") == 96
    end

    visit companies_path
    assert_selector "a.table__name", text: "Alder & Pine Studio"
    within("a.table__name", text: "Alder & Pine Studio") { assert_selector "img.avatar__image" }
  end

  test "the header avatar uploads and removes a contact's photo" do
    contact = contacts(:jordan)
    visit contact_path(contact)
    assert_selector ".page-heading .avatar", text: "JE"

    find(".avatar-uploader summary").click
    attach_file "Upload photo", file_fixture("photo.jpg"), make_visible: true
    assert_text "Photo updated."
    assert_selector ".page-heading img.avatar__image"

    a_moment_later
    find(".avatar-uploader summary").click
    attach_file "Upload photo", file_fixture("logo.svg"), make_visible: true
    assert_text "Photo must be a PNG, JPG, or WebP image"
    assert_selector ".page-heading img.avatar__image"

    a_moment_later
    find(".avatar-uploader summary").click
    say_yes("Remove this photo? The image is deleted for good; only a backup can bring it back.") { click_button "Remove photo" }
    assert_text "Photo removed."
    assert_selector ".page-heading .avatar", text: "JE"
    assert_no_selector ".page-heading img.avatar__image"
  end

  test "files upload to a deal, download and are removed" do
    deal = deals(:renewal)
    visit deal_path(deal)
    assert_text "No files yet."

    attach_file "Add files", [ file_fixture("welcome.txt"), file_fixture("photo.webp") ]
    click_button "Upload"
    assert_text "2 files uploaded."
    assert_selector ".file-list__name", text: "welcome.txt"
    assert_selector ".file-list__name", text: "photo.webp"
    assert_selector "a[href^='/deals/#{deal.id}/files/']", text: "Download", count: 2

    say_yes("Remove welcome.txt? The file is deleted for good; only a backup can bring it back.") { click_button "Remove welcome.txt" }
    assert_text "Removed welcome.txt."
    assert_no_selector ".file-list__name", text: "welcome.txt"
    assert_selector ".file-list__name", text: "photo.webp"
  end
end
