require "test_helper"

class TagTest < ActiveSupport::TestCase
  test "normalizes tag name and enforces case-insensitive uniqueness" do
    tag = Tag.new(name: "  #VIP  ")
    assert_not tag.valid?
    assert_includes tag.errors[:name], "has already been taken"

    fresh = Tag.create!(name: "  #Key   Account  ")
    assert_equal "key account", fresh.name
  end

  test "tag_list assigns, normalizes, deduplicates, and updates tags on contacts and companies" do
    contact = Contact.create!(first_name: "Tagged", tag_list: " #VIP,  Prospect , vip , ")
    assert_equal %w[prospect vip], contact.reload.tag_names
    assert_equal "prospect, vip", contact.tag_list

    contact.update!(tag_list: "wholesale")
    assert_equal %w[wholesale], contact.reload.tag_names

    company = companies(:harbor)
    company.update!(tag_list: "Partner, Regional")
    assert_equal %w[partner regional], company.reload.tag_names
  end

  test "tagged_with filters records case-insensitively and ignores blank" do
    assert_equal [ contacts(:jordan).id ], Contact.active.tagged_with("VIP").pluck(:id)
    assert_equal [ contacts(:jordan).id ], Contact.active.tagged_with("#wholesale").pluck(:id)
    assert_equal [], Contact.active.tagged_with("nonexistent").pluck(:id)
    assert_equal Contact.active.count, Contact.active.tagged_with("").count

    assert_equal [ companies(:northstar).id ], Company.active.tagged_with("partner").pluck(:id)
  end
end
