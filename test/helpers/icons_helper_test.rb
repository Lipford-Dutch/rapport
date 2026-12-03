require "test_helper"

class IconsHelperTest < ActionView::TestCase
  test "renders an icon inline so it takes currentColor" do
    html = icon("plus")
    assert_includes html, "<svg "
    assert_includes html, 'stroke="currentColor"'
    assert_includes html, 'class="icon"'
    assert_includes html, 'aria-hidden="true"'
    assert_predicate html, :html_safe?
  end

  test "adds size and extra classes" do
    assert_includes icon("plus", size: :sm, class: "x"), 'class="icon icon--sm x"'
  end

  test "a labelled icon is announced" do
    html = icon("search", label: "Search")
    assert_includes html, 'role="img"'
    assert_includes html, 'aria-label="Search"'
    assert_not_includes html, "aria-hidden"
  end

  test "an unknown icon name raises" do
    assert_raises(ArgumentError) { icon("no-such-icon") }
    assert_raises(ArgumentError) { icon("../../../config/master") }
  end
end
