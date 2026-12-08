require "test_helper"

class RecordAttachmentsTest < ActiveSupport::TestCase
  def upload(name, content_type = nil)
    path = file_fixture(name)
    { io: path.open, filename: path.basename.to_s, content_type: content_type }.compact
  end

  test "a contact takes a PNG, JPEG or WebP photo" do
    contact = contacts(:jordan)
    { "logo.png" => "image/png", "photo.jpg" => "image/jpeg", "photo.webp" => "image/webp" }.each do |name, type|
      contact.avatar.attach(upload(name))
      assert contact.valid?, contact.errors.full_messages.to_sentence
      assert contact.save
      assert_predicate contact.reload, :picture?
      assert_equal type, contact.avatar.blob.content_type
    end
  end

  test "an SVG photo or logo is refused, even under a PNG name" do
    contact = contacts(:jordan)
    contact.avatar = upload("logo.svg", "image/svg+xml")
    assert_not contact.save
    assert_includes contact.errors[:avatar], "must be a PNG, JPG, or WebP image"
    assert_not_predicate contact, :picture?

    company = companies(:northstar)
    company.logo = upload("disguised.png", "image/png")
    assert_not company.save
    assert_includes company.errors[:logo], "must be a PNG, JPG, or WebP image"
    assert_not company.reload.logo.attached?
  end

  test "a picture over 5 MB is refused" do
    company = companies(:northstar)
    company.logo = { io: StringIO.new(file_fixture("logo.png").binread + ("\0" * 5.megabytes)), filename: "big.png" }
    assert_not company.save
    assert_includes company.errors[:logo], "is too large (the most is 5 MB)"
  end

  test "remove_logo drops the logo, and a new upload wins over it" do
    company = companies(:northstar)
    company.update!(logo: upload("logo.png"))
    assert_predicate company.reload, :picture?

    company.update!(remove_logo: "1", logo: upload("photo.webp"))
    assert_equal "image/webp", company.reload.logo.blob.content_type

    company.update!(remove_logo: "1")
    assert_not company.reload.logo.attached?
  end

  test "the variants are 96 pixels: cropped for a photo, fitted for a logo" do
    contact = contacts(:jordan)
    contact.update!(avatar: upload("logo.png"))
    image = Vips::Image.new_from_buffer(contact.picture_variant.processed.download, "")
    assert_equal [ 96, 96 ], [ image.width, image.height ]

    company = companies(:northstar)
    company.update!(logo: upload("logo.png"))
    image = Vips::Image.new_from_buffer(company.picture_variant.processed.download, "")
    assert_equal [ 96, 58 ], [ image.width, image.height ]
  end

  test "contacts, companies and deals keep files, each up to 25 MB" do
    [ contacts(:jordan), companies(:northstar), deals(:renewal) ].each do |record|
      assert record.files.attach(upload("welcome.txt"), upload("page.html"))
      assert_equal %w[page.html welcome.txt], record.reload.files.map { |f| f.filename.to_s }.sort
    end

    deal = deals(:renewal)
    big = { io: StringIO.new("x" * (25.megabytes + 1)), filename: "huge.bin" }
    assert_not deal.files.attach(big)
    assert_includes deal.errors[:files], "huge.bin is too large (the most is 25 MB)"
    assert_equal 2, deal.reload.files.count
  end
end
