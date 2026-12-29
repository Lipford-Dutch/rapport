require "test_helper"

class RecordAttachmentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:member))
  end

  def image(name = "logo.png", type = "image/png")
    fixture_file_upload(name, type)
  end

  test "the header menu uploads, shows and removes a contact's photo" do
    contact = contacts(:jordan)
    patch contact_avatar_path(contact), params: { picture: { image: image } }
    assert_redirected_to contact_path(contact)
    assert_equal "Photo updated.", flash[:notice]
    assert_predicate contact.reload, :picture?

    get contact_avatar_path(contact, v: contact.avatar.blob_id)
    assert_response :success
    assert_equal "image/png", response.media_type
    assert_includes response.headers["Cache-Control"], "private"
    assert_equal [ 96, 96 ], Vips::Image.new_from_buffer(response.body, "").then { |i| [ i.width, i.height ] }

    get contact_path(contact)
    assert_select ".avatar-uploader img.avatar__image[alt='']"
    assert_select ".avatar-uploader button", text: /Remove photo/
    assert_select "form[data-turbo-confirm='Remove this photo? The image is deleted for good; only a backup can bring it back.']"

    delete contact_avatar_path(contact)
    assert_redirected_to contact_path(contact)
    assert_not contact.reload.avatar.attached?
    get contact_avatar_path(contact)
    assert_response :not_found
  end

  test "an SVG logo is refused with a sentence" do
    company = companies(:northstar)
    patch company_logo_path(company), params: { picture: { image: image("logo.svg", "image/svg+xml") } }
    assert_redirected_to company_path(company)
    assert_equal "Logo must be a PNG, JPG, or WebP image", flash[:alert]
    assert_not company.reload.logo.attached?
  end

  test "the original is sent when a variant cannot be made" do
    company = companies(:northstar)
    company.update!(logo: { io: file_fixture("broken.png").open, filename: "broken.png" })
    get company_logo_path(company)
    assert_response :success
    assert_equal "image/png", response.media_type
    assert_equal file_fixture("broken.png").binread, response.body
  end

  test "the edit forms upload and remove a picture" do
    company = companies(:northstar)
    patch company_path(company), params: { company: { name: company.name, logo: image("photo.webp", "image/webp") } }
    assert_redirected_to company_path(company)
    assert_equal "image/webp", company.reload.logo.blob.content_type

    get edit_company_path(company)
    assert_select "input[type=checkbox][name='company[remove_logo]']"
    assert_select "input[type=file][name='company[logo]'][accept='image/png,image/jpeg,image/webp']"

    patch company_path(company), params: { company: { name: company.name, remove_logo: "1" } }
    assert_not company.reload.logo.attached?

    post contacts_path, params: { contact: { first_name: "Avery", avatar: image("photo.jpg", "image/jpeg") } }
    assert_equal "image/jpeg", Contact.order(:id).last.avatar.blob.content_type

    patch contact_path(contacts(:jordan)), params: { contact: { first_name: "Jordan", avatar: image("logo.svg", "image/svg+xml") } }
    assert_response :unprocessable_entity
    assert_not contacts(:jordan).reload.avatar.attached?
  end

  test "files upload, list, download as attachments and are removed" do
    [ [ contacts(:jordan), :contact ], [ companies(:northstar), :company ], [ deals(:renewal), :deal ] ].each do |record, key|
      post polymorphic_path([ record, :files ]), params: { record_files: { files: [ "", fixture_file_upload("welcome.txt", "text/plain"), fixture_file_upload("page.html", "text/html") ] } }
      assert_redirected_to polymorphic_path(record)
      assert_equal "2 files uploaded.", flash[:notice]

      get polymorphic_path(record)
      assert_select ".file-list__name", text: "page.html"
      assert_select ".file-list__name", text: "welcome.txt"

      assert_select "form[data-turbo-confirm='Remove page.html? The file is deleted for good; only a backup can bring it back.']"

      file = record.files.attachments.find { |a| a.filename.to_s == "page.html" }
      get polymorphic_path([ record, :file ], id: file.id)
      assert_response :success
      assert_match(/\Aattachment; filename="page.html"/, response.headers["Content-Disposition"])
      assert_equal "sandbox", response.headers["Content-Security-Policy"]
      assert_not_equal "text/html", response.media_type

      delete polymorphic_path([ record, :file ], id: file.id)
      assert_not ActiveStorage::Blob.exists?(file.blob_id)
      assert_redirected_to polymorphic_path(record)
      assert_equal "Removed page.html.", flash[:notice]
      assert_equal %w[welcome.txt], record.reload.files.map { |f| f.filename.to_s }, key
    end
  end

  test "a file belongs to its own record" do
    contacts(:jordan).files.attach(io: StringIO.new("hi"), filename: "note.txt")
    file = contacts(:jordan).files.attachments.first
    get contact_file_path(contacts(:maya), file)
    assert_response :not_found
    delete contact_file_path(contacts(:maya), file)
    assert_response :not_found
    assert contacts(:jordan).reload.files.attached?
  end

  test "an empty upload is refused" do
    post deal_files_path(deals(:renewal)), params: { record_files: { files: [ "" ] } }
    assert_redirected_to deal_path(deals(:renewal))
    assert_equal "Choose one or more files to upload.", flash[:alert]
  end

  test "Active Storage's public blob routes are not drawn" do
    assert_not Rails.application.routes.named_routes.key?(:rails_service_blob)
  end

  test "pictures and files are in a backup, and a resized copy lost in a restore is made again" do
    contact = contacts(:jordan)
    contact.update!(avatar: { io: file_fixture("logo.png").open, filename: "jordan.png" })
    contact.files.attach(io: StringIO.new("quote"), filename: "quote.txt")
    get contact_avatar_path(contact)
    assert_response :success

    members = Rapport::Backup::Location.current.upload_files.map(&:first)
    [ contact.avatar.blob, contact.files.first.blob ].each do |blob|
      assert_includes members, "uploads/#{blob.key[0, 2]}/#{blob.key[2, 2]}/#{blob.key}"
    end

    variant_dir = ActiveStorage::Blob.service.path_for("variants/#{contact.avatar.blob.key}")
    assert File.directory?(variant_dir)
    FileUtils.rm_rf(variant_dir)
    get contact_avatar_path(contact)
    assert_response :success
    assert_equal 96, Vips::Image.new_from_buffer(response.body, "").width
  end
end
