require "test_helper"

class CompanyTest < ActiveSupport::TestCase
  test "validates name, website scheme, and unique external_id" do
    company = Company.new(name: "", website: "javascript:alert(1)", external_id: companies(:northstar).external_id)
    assert_not company.valid?
    assert_includes company.errors[:name], "can't be blank"
    assert_includes company.errors[:website], "must start with http:// or https://"
    assert_includes company.errors[:external_id], "has already been taken"
  end

  test "allows blank external_id on multiple companies" do
    first = Company.create!(name: "One", external_id: " ")
    second = Company.create!(name: "Two", external_id: "")
    assert_nil first.external_id
    assert_nil second.external_id
  end

  test "archivable concern archives and restores" do
    company = companies(:northstar)
    assert company.active?

    company.archive!
    assert company.archived?
    assert_includes Company.archived, company

    company.restore!
    assert company.active?
  end

  test "sorted_by uses allow-listed columns and falls back to default" do
    asc = Company.active.sorted_by("name", "asc").pluck(:id)
    desc = Company.active.sorted_by("name", "desc").pluck(:id)
    assert_equal [ companies(:harbor).id, companies(:northstar).id ], asc
    assert_equal [ companies(:northstar).id, companies(:harbor).id ], desc

    fallback = Company.active.sorted_by("1; DROP TABLE companies", "asc").pluck(:id)
    assert_equal asc, fallback
  end
end
