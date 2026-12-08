require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  include TasksHelper

  test "format_date shows the year and uses the app's time zone" do
    Time.use_zone("America/New_York") do
      time = Time.utc(2026, 12, 8, 2, 29)
      html = format_date(time)
      # 02:29 UTC is still Dec 7 in New York
      assert_dom_equal %(<time datetime="2026-12-07T21:29:00-05:00" title="Dec 7, 2026 at 9:29 PM EST" class="num">Dec 7, 2026</time>), html
    end
  end

  test "format_date with the time uses a 12-hour clock and the local-time controller" do
    Time.use_zone("UTC") do
      html = format_date(Time.utc(2026, 12, 8, 2, 29), with_time: true)
      assert_dom_equal %(<time datetime="2026-12-08T02:29:00Z" title="Dec 8, 2026 at 2:29 AM UTC" class="num" data-controller="local-time">Dec 8, 2026 · 2:29 AM</time>), html
    end
  end

  test "format_date keeps the year for a date in the current year" do
    assert_includes format_date(Time.current), Time.current.year.to_s
  end

  test "format_date shows None for nil" do
    assert_dom_equal %(<span class="muted">None</span>), format_date(nil)
  end

  test "task_due_date includes the year" do
    assert_dom_equal %(<time datetime="#{Date.current.year}-03-04" title="#{Date.current.year}-03-04" class="num">Mar 4, #{Date.current.year}</time>),
      task_due_date(Date.new(Date.current.year, 3, 4))
  end

  test "external_link drops the scheme and trailing slash from the label but not the href" do
    html = external_link("https://www.example.com/")
    assert_dom_equal %(<a class="table__link" target="_blank" rel="noopener noreferrer" href="https://www.example.com/">www.example.com</a>), html
    assert_includes external_link("http://example.com/path/"), ">example.com/path</a>"
  end

  test "external_link leaves a non-web value as text" do
    assert_dom_equal %(<span>ftp://example.com</span>), external_link("ftp://example.com")
    assert_dom_equal %(<span class="muted">None</span>), external_link("")
  end
end
