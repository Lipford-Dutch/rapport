require "test_helper"

class AvatarHelperTest < ActionView::TestCase
  tests ApplicationHelper

  test "the monogram skips punctuation" do
    assert_equal "AP", monogram("Alder & Pine Studio")
    assert_equal "OB", monogram("O'Brien, Bell")
    assert_equal "JE", monogram("  jordan   ellis ")
    assert_equal "?", monogram("&&")
    assert_equal "?", monogram(nil)
  end

  test "takes a name, a contact or a company" do
    assert_dom_equal '<span class="avatar" aria-hidden="true">AP</span>', avatar("Alder & Pine Studio")
    assert_dom_equal '<span class="avatar avatar--lg" aria-hidden="true">JE</span>', avatar(contacts(:jordan), size: :lg)
    html = avatar(companies(:northstar))
    assert_includes html, "avatar--company"
    assert_not_includes html, "<img"
  end

  test "an uploaded photo or logo is shown from the signed-in route" do
    contact = contacts(:jordan)
    contact.update!(avatar: { io: file_fixture("logo.png").open, filename: "jordan.png" })
    html = avatar(contact, size: :lg)
    assert_includes html, "avatar--image"
    assert_includes html, %(src="/contacts/#{contact.id}/avatar?v=#{contact.avatar.blob_id}")
    assert_includes html, 'alt=""'

    company = companies(:northstar)
    company.update!(logo: { io: file_fixture("logo.png").open, filename: "logo.png" })
    html = avatar(company)
    assert_includes html, "avatar avatar--company avatar--image"
    assert_includes html, %(src="/companies/#{company.id}/logo?v=#{company.logo.blob_id}")
  end
end
