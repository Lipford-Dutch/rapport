require "test_helper"

class PageTest < ActiveSupport::TestCase
  test "paginates and clamps page bounds" do
    page = Page.paginate(Company.active.order(:id), page: 1, per_page: 1)
    assert_equal 1, page.number
    assert_equal 2, page.total_pages
    assert_equal 2, page.total_count
    assert_nil page.prev_page
    assert_equal 2, page.next_page
    assert_equal [ companies(:northstar) ], page.records.to_a

    clamped = Page.paginate(Company.active.order(:id), page: 99, per_page: 1)
    assert_equal 2, clamped.number
    assert_equal [ companies(:harbor) ], clamped.records.to_a
    assert_equal 1, clamped.prev_page
    assert_nil clamped.next_page
  end
end
