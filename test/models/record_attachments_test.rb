require "test_helper"
require_relative "../test_helpers/upload_test_helper"

class RecordAttachmentsTest < ActiveSupport::TestCase
  include UploadTestHelper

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

  test "a phone photo is turned upright, as its EXIF orientation says" do
    sideways = red_and_blue.mutate { |image| image.set_type!(GObject::GINT_TYPE, "orientation", 6) }
    [ contacts(:jordan), companies(:northstar) ].zip([ [ 96, 96 ], [ 48, 96 ] ]).each do |record, size|
      image = shown(record, sideways.write_to_buffer(".jpg"), "phone.jpg")
      assert_equal size, [ image.width, image.height ]
      assert_red image, 0.5, 0.05
      assert_blue image, 0.5, 0.95
    end
  end

  test "a transparent PNG stays transparent" do
    alpha = Vips::Image.black(200, 100).draw_rect([ 255 ], 0, 0, 100, 100, fill: true)
    image = shown(companies(:northstar), red_and_blue.bandjoin(alpha).write_to_buffer(".png"), "clear.png")
    assert_equal [ 96, 48, 4 ], [ image.width, image.height, image.bands ]
    assert_equal 255, image.getpoint(5, 24).last
    assert_equal 0, image.getpoint(90, 24).last
  end

  test "an animated GIF is refused, and an animated WebP shows its first frame" do
    frames = Vips::Image.arrayjoin([ red_and_blue, red_and_blue.invert ], across: 1).copy(interpretation: :srgb)
      .mutate { |image| image.set_type!(GObject::GINT_TYPE, "page-height", 100) }
    contact = contacts(:jordan)
    assert_not contact.update(avatar: { io: StringIO.new(frames.write_to_buffer(".gif")), filename: "moving.gif" })
    assert_includes contact.errors[:avatar], "must be a PNG, JPG, or WebP image"

    image = shown(companies(:northstar), frames.write_to_buffer(".webp"), "moving.webp")
    assert_equal [ 96, 48 ], [ image.width, image.height ]
    assert_red image, 0.05, 0.5
    assert_blue image, 0.95, 0.5
  end

  test "a picture of very many pixels is made small" do
    huge = Vips::Image.black(9000, 7000, bands: 3).copy(interpretation: :srgb).write_to_buffer(".jpg")
    image = shown(companies(:northstar), huge, "huge.jpg")
    assert_equal [ 96, 75 ], [ image.width, image.height ]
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

  private
    # 200 by 100: red on the left, blue on the right.
    def red_and_blue
      Vips::Image.black(200, 100, bands: 3).copy(interpretation: :srgb)
        .draw_rect([ 255, 0, 0 ], 0, 0, 100, 100, fill: true).draw_rect([ 0, 0, 255 ], 100, 0, 100, 100, fill: true)
    end

    # The picture as the app shows it, after an upload of these bytes.
    def shown(record, bytes, filename)
      record.update!(record.picture_name => { io: StringIO.new(bytes), filename: filename })
      Vips::Image.new_from_buffer(record.picture_variant.processed.download, "")
    end

    def assert_red(image, x, y)
      red, _green, blue = image.getpoint((image.width * x).to_i, (image.height * y).to_i)
      assert red > 200 && blue < 50, "expected red, got #{[ red, blue ]}"
    end

    def assert_blue(image, x, y)
      red, _green, blue = image.getpoint((image.width * x).to_i, (image.height * y).to_i)
      assert blue > 200 && red < 50, "expected blue, got #{[ red, blue ]}"
    end
end
